# Changelog

All notable changes to NAKASHA are recorded here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed
- `nakasha-cli --dump-lines` now masks every letter as `x` and every digit as `9`
  (preserving spaces, separators, and column positions) so calibration dumps do not
  expose party or advocate names. Pass `--raw` with `--dump-lines` to print the
  unmasked board text (with the stderr warning).

## [0.1.0] - Initial release

### Added
- Drag-and-drop / file picker import of High Court board and cause-list
  PDFs.
- Calibrated parser for the Bar Association Daily Board format. Format
  detection scores each parser and picks the highest; any page carrying no
  text layer is named to you rather than silently contributing nothing.
- Calibrated parser for the High Court Daily Main Causelist format.
- Layout-based fallback parser for boards whose format is not yet
  calibrated, so unrecognised courts still produce a usable table.
- Name-matching engine with support for initials, aliases, and common
  Indian name orderings (e.g. `S. Kumar` matching `Fiktorne, Kumar`).
- Per-matter matching that records which of the advocate's names caused
  each row to be included.
- Output PDF containing only the advocate's matters, formatted as a
  six-column table: Name of Court, Sr., Number, Name of Case, Office
  note given, Name of the counsels.
- Saved advocate name list, persisted in macOS user defaults and
  editable in the UI.
- Universal build (arm64 + x86_64), Developer ID signed and notarised.
- DMG distributable with an `/Applications` symlink for drag-and-drop
  install.

### Security
- App Sandbox enabled.
- `files.user-selected.read-write` entitlement granted.
- No network entitlement of any kind granted. Verified by source
  inspection and by the absence of network symbols in the shipped
  binary.

### Notes
- This is the first public build. Scanned image-only PDFs are not yet
  OCR'd by the app; pre-process them with `ocrmypdf` or Acrobat before
  opening.
