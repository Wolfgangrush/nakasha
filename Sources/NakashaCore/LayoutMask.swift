import Foundation

/// Masks board text for diagnostic output so calibration dumps preserve column geometry
/// without exposing party names, advocate names, or case numbers.
public enum LayoutMask {

    /// Replaces every letter with `x` and every digit with `9`, leaving all other
    /// characters (spaces, `/`, `.`, `|`, punctuation) in place.
    ///
    /// Maps one `Character` in to one `Character` out so column indices and line widths
    /// in `LayoutLine` are unchanged.
    public static func mask(_ text: String) -> String {
        String(text.map { ch in
            if ch.isLetter { return "x" }
            if ch.isNumber { return "9" }
            return ch
        })
    }
}
