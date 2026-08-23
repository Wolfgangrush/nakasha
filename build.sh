#!/usr/bin/env bash
# NAKASHA — universal macOS build script.
# Six steps. Fails loudly on any missing artifact.
set -euo pipefail

# Resolve repo root (this script lives at the repo root next to Package.swift).
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

APP_NAME="NAKASHA"
DISPLAY_NAME="NAKASHA"
BUNDLE_ID="net.wolfgangrush.nakasha"
VERSION="0.1.0"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
DMG_DIR="$HOME/Downloads/Dmgs"
DMG_PATH="$DMG_DIR/NAKASHA-v$VERSION.dmg"
DMG_STAGE="$BUILD_DIR/dmg-stage"

# WHY A STAGE DIRECTORY OUTSIDE THE REPO — this is load-bearing. This repo lives under
# ~/Desktop, which is served by a cloud file provider (iCloud Drive and OneDrive both sync
# it). The provider continuously stamps 'com.apple.FinderInfo' and
# 'com.apple.fileprovider.fpfs#P' onto the .app bundle, and codesign then refuses with
# "resource fork, Finder information, or similar detritus not allowed". Stripping the
# attribute in place loses the race: the provider re-applies it within about two seconds.
# The only reliable fix is to copy the bundle OUT of the synced tree with
# `ditto --norsrc --noextattr --noacl`, sign it THERE, and build the DMG from that copy.
# "${TMPDIR:-/tmp}" is per-user and not under any provider.
# v0.1.0 shipped ad-hoc signed partly because of this. Do not "simplify" it back.
STAGE="${STAGE:-${TMPDIR:-/tmp}/nakasha-build}"
STAGE_APP="$STAGE/$APP_NAME.app"

step() { echo; echo "[$1/6] $2"; }
fail() { echo "BUILD FAILED: $1" >&2; exit 1; }

# ---------------------------------------------------------------------------
step 1 "Building universal release binary (arm64 + x86_64)"
# ---------------------------------------------------------------------------
swift build --configuration release --arch arm64 --arch x86_64

# Locate the produced executable. SwiftPM on newer toolchains uses the
# .build/apple/Products path; older ones use .build/<config>.
BIN_PATH="$ROOT/.build/apple/Products/Release/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  BIN_PATH="$(swift build --configuration release --show-bin-path)/$APP_NAME"
fi
[[ -x "$BIN_PATH" ]] || fail "Release binary not found at $BIN_PATH"
echo "    binary: $BIN_PATH"

# ---------------------------------------------------------------------------
step 2 "Assembling $APP_NAME.app bundle"
# ---------------------------------------------------------------------------
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>             <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>             <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>                   <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>            <string>$DISPLAY_NAME</string>
    <key>CFBundleIconFile</key>               <string>AppIcon</string>
    <key>CFBundleVersion</key>                <string>1</string>
    <key>CFBundleShortVersionString</key>     <string>$VERSION</string>
    <key>CFBundlePackageType</key>            <string>APPL</string>
    <key>LSMinimumSystemVersion</key>         <string>13.0</string>
    <key>NSHighResolutionCapable</key>        <true/>
    <key>NSPrincipalClass</key>               <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>       <string>Apache-2.0 — Copyright 2026 Rushikesh R. Mahajan (wolfgang_rush)</string>
</dict>
</plist>
PLIST

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$RES_DIR/../../Resources/AppIcon.icns" || -f "$ROOT/Resources/AppIcon.icns" ]]; then
  ICNS_SRC="$ROOT/Resources/AppIcon.icns"
  cp "$ICNS_SRC" "$RES_DIR/AppIcon.icns"
  echo "    icon:    copied AppIcon.icns"
else
  echo "    icon:    WARN AppIcon.icns not found in Resources/ — bundle has no icon"
fi

[[ -d "$APP_DIR" ]] || fail "App bundle was not assembled"
[[ -x "$MACOS_DIR/$APP_NAME" ]] || fail "Executable missing inside bundle"
[[ -f "$CONTENTS/Info.plist" ]] || fail "Info.plist missing"
echo "    bundle:  $APP_DIR"

# ---------------------------------------------------------------------------
step 3 "Codesigning the bundle"
# ---------------------------------------------------------------------------
# Copy out of the synced tree first. See the STAGE note at the top of this script.
rm -rf "$STAGE_APP"
mkdir -p "$STAGE"
ditto --norsrc --noextattr --noacl "$APP_DIR" "$STAGE_APP"
# Defensive: strip anything that survived the ditto. One syscall, and codesign still
# refuses a bundle carrying "resource fork, Finder information, or similar detritus".
xattr -cr "$STAGE_APP"

NOTARISED=0
SIGNED_WITH_DEVELOPER_ID=0
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  echo "    using Developer ID: $DEVELOPER_ID"
  # WHY --timestamp and not --timestamp=none: the secure timestamp binds the signature to
  # a point in time independent of the certificate's validity period. The developer
  # account may not be renewed; with a secure timestamp the signature still verifies after
  # the certificate expires. Without one, the signature dies when the certificate does.
  # Apple will not notarise an ad-hoc signature, so this branch is also the notary gate.
  if codesign --force --deep --timestamp --options runtime \
              --entitlements "$ROOT/entitlements.plist" \
              --sign "$DEVELOPER_ID" "$STAGE_APP"; then
    SIGNED_WITH_DEVELOPER_ID=1
    echo "    signed with Developer ID (secure timestamp included)"
  elif codesign --force --deep --timestamp=none --options runtime \
                --entitlements "$ROOT/entitlements.plist" \
                --sign "$DEVELOPER_ID" "$STAGE_APP"; then
    SIGNED_WITH_DEVELOPER_ID=1
    echo "    WARNING: timestamp server unreachable — signed WITHOUT a secure timestamp." >&2
    echo "    WARNING: this signature becomes unverifiable when the certificate expires." >&2
  else
    fail "Developer ID signing did not complete. Run this from an interactive Terminal: the keychain cannot prompt for the private key otherwise, and codesign silently degrades to ad-hoc."
  fi

  # Prove the signature is a real Developer ID one. codesign can return 0 having produced
  # an ad-hoc signature when the keychain could not be read, which is how v0.1.0 shipped
  # with TeamIdentifier=not set. Assert it rather than trust the exit code.
  # Capture first, then match. `codesign -dvv | grep -q` looks correct and is not:
  # grep -q exits on the first match, SIGPIPEs codesign, and under `set -o pipefail` the
  # pipeline reports failure — so a GOOD signature reads as a bad one.
  SIG_INFO="$(codesign -dvv "$STAGE_APP" 2>&1 || true)"
  if ! printf '%s' "$SIG_INFO" | grep -q "TeamIdentifier=[A-Z0-9]"; then
    fail "signing produced no TeamIdentifier — this is an ad-hoc signature wearing a Developer ID label. Apple will refuse to notarise it."
  fi

  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "    submitting for notarisation (profile: $NOTARY_PROFILE)"
    ZIP_PATH="$STAGE/$APP_NAME-notary.zip"
    rm -f "$ZIP_PATH"
    ditto -c -k --keepParent --norsrc --noextattr "$STAGE_APP" "$ZIP_PATH"
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$STAGE_APP"
    NOTARISED=1
  else
    echo "    NOTARY_PROFILE not set — skipping notarisation"
  fi
else
  echo "    ad-hoc signing (DEVELOPER_ID not set)"
  echo "    NOTE: an ad-hoc signed app downloaded from GitHub WILL be refused by Gatekeeper," >&2
  echo "          and Apple will not notarise it. Set DEVELOPER_ID to ship publicly." >&2
  codesign --force --deep \
           --sign - \
           --options runtime \
           --entitlements "$ROOT/entitlements.plist" \
           "$STAGE_APP"
fi

# Bring the signed bundle back for local convenience. A signed app copied back into the
# synced tree KEEPS its signature; it simply cannot be re-signed in place afterwards.
rm -rf "$APP_DIR"
ditto --norsrc --noextattr --noacl "$STAGE_APP" "$APP_DIR"

# ---------------------------------------------------------------------------
step 4 "Verifying signature and that the binary launches"
# ---------------------------------------------------------------------------
# Verify the STAGE copy — that is the bundle that goes into the DMG and ships. The
# convenience copy under build/ is re-stamped by the cloud provider and is not the artefact.
codesign --verify --strict --verbose "$STAGE_APP"

# Verify the ARCHITECTURES and the ABSENCE OF A NETWORK ENTITLEMENT, and do NOT execute the
# binary. It is a SwiftUI app: running it starts an event loop and the build hangs forever
# with no output, which looks exactly like a compiler that has stalled.
lipo -archs "$STAGE_APP/Contents/MacOS/$APP_NAME"
if codesign -d --entitlements - "$STAGE_APP" 2>&1 | grep -qi "network"; then
  fail "A network entitlement is present. That breaks the product's central promise."
fi
echo "    entitlements: no network entitlement present (verified)"

# Does it actually RUN? A signature that verifies proves nothing about launch.
# On 2026-08-16 a nil-unwrap in a static initialiser crashed the app before it drew
# a window, and every check above still passed — the build was packaged, installed
# and handed over broken. Launch it, wait, and require it to still be alive.
# It must be BACKGROUNDED: a GUI app run in the foreground blocks the build forever,
# which is why the earlier `--help` version of this check had to be removed.
"$STAGE_APP/Contents/MacOS/$APP_NAME" >/dev/null 2>&1 &
SMOKE_PID=$!
sleep 4
if kill -0 "$SMOKE_PID" 2>/dev/null; then
  kill "$SMOKE_PID" 2>/dev/null || true
  wait "$SMOKE_PID" 2>/dev/null || true
  echo "    launch:       OK — still running after 4s"
else
  wait "$SMOKE_PID" 2>/dev/null; SMOKE_RC=$?
  fail "the app exited on its own (code $SMOKE_RC) instead of staying up — it crashes on launch"
fi

# ---------------------------------------------------------------------------
step 5 "Building distributable DMG into $DMG_DIR"
# ---------------------------------------------------------------------------
mkdir -p "$DMG_DIR"
rm -f "$DMG_PATH"
# The DMG stage also lives outside the synced tree: hdiutil copies extended attributes
# into the image, so staging under ~/Desktop would bake the provider's stamps — and thus
# a broken signature — into the artefact users download.
DMG_STAGE="$STAGE/dmg-stage"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
ditto --norsrc --noextattr --noacl "$STAGE_APP" "$DMG_STAGE/$APP_NAME.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create -volname "NAKASHA $VERSION" \
               -srcfolder "$DMG_STAGE" \
               -ov -format UDZO \
               "$DMG_PATH"
[[ -f "$DMG_PATH" ]] || fail "DMG was not produced at $DMG_PATH"
echo "    dmg:     $DMG_PATH"

# Notarise the DMG ITSELF, not only the app inside it. The DMG is the file the user
# downloads, so it is the file that receives the quarantine flag, and Gatekeeper assesses
# it on open. An unstapled DMG containing a stapled app still shows a warning offline.
if [[ "$NOTARISED" == "1" ]]; then
  echo "    submitting the DMG for notarisation"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  echo "    dmg notarised and stapled"
fi

# ---------------------------------------------------------------------------
step 6 "Reporting"
# ---------------------------------------------------------------------------
echo
echo "Done."
echo
echo "  App bundle : $STAGE_APP  (signed original)"
echo "  Local copy : $APP_DIR  (convenience; re-stamped by the cloud provider)"
echo "  DMG        : $DMG_PATH"
echo
# Report the REAL Gatekeeper position rather than a hardcoded assumption. Until
# 2026-08-23 this footer always claimed "ad-hoc signed, not notarised", which would have
# been a lie the moment notarisation started working.
echo "Gatekeeper:"
spctl --assess --type execute --verbose=4 "$STAGE_APP" 2>&1 | sed 's/^/  /' || true
echo
if [[ "$NOTARISED" == "1" ]]; then
  echo "  Signed with Developer ID and notarised by Apple, ticket stapled."
  echo "  Users double-click and it opens. No warning, no quarantine removal, no"
  echo "  trip to System Settings. Distribute $DMG_PATH as-is."
elif [[ "$SIGNED_WITH_DEVELOPER_ID" == "1" ]]; then
  echo "  Signed with Developer ID but NOT notarised (NOTARY_PROFILE unset)."
  echo "  macOS will warn on first open. To remove that, re-run as:"
  echo "      DEVELOPER_ID=\"$DEVELOPER_ID\" NOTARY_PROFILE=<profile> ./build.sh"
else
  echo "  Ad-hoc signed (DEVELOPER_ID unset). macOS will REFUSE to open the app when it"
  echo "  is downloaded, and Apple will not notarise an ad-hoc signature."
  echo "  For a public release, re-run as:"
  echo "      DEVELOPER_ID=\"Developer ID Application: <name> (<TEAMID>)\" \\"
  echo "        NOTARY_PROFILE=<profile> ./build.sh"
  echo
  echo "  Local-only workaround, for a build you are not distributing:"
  echo "      xattr -dr com.apple.quarantine \"$APP_DIR\""
fi

# Only meaningful when the app is NOT notarised. A notarised app opens on a
# double-click, so telling the user about right-click > Open would be noise.
if [[ "$NOTARISED" != "1" ]]; then
  echo
  echo "  Right-click > Open is a third option. It worked on older macOS and is no"
  echo "  longer dependable on recent versions, so do not lead with it — a user who"
  echo "  tries only that concludes the app is broken."
fi
echo
