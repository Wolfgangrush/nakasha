import XCTest
@testable import NakashaCore

final class LayoutMaskTests: XCTestCase {

    func testMasksMatterLinePreservingLengthAndSeparators() {
        let line = "  12   WP/7034/2091   ALPHA FIKTORNE vs. BETA ZETA      A. B. COUNSEL | C. D. ADVOCATE"
        let masked = LayoutMask.mask(line)

        XCTAssertEqual(masked.count, line.count)
        XCTAssertTrue(masked.allSatisfy { !$0.isLetter || $0 == "x" },
                      "masked line must contain no letter other than x: \(masked)")
        XCTAssertTrue(masked.allSatisfy { !$0.isNumber || $0 == "9" },
                      "masked line must contain no digit other than 9: \(masked)")

        for (orig, mask) in zip(line, masked) {
            if !orig.isLetter && !orig.isNumber {
                XCTAssertEqual(mask, orig, "separator or space must remain at the same position")
            }
        }

        XCTAssertEqual(
            masked,
            "  99   xx/9999/9999   xxxxx xxxxxxxx xx. xxxx xxxx      x. x. xxxxxxx | x. x. xxxxxxxx"
        )
    }

    func testMasksDevanagariLettersAndDigits() {
        let digits = "०१२३४५६७८९"
        XCTAssertEqual(LayoutMask.mask(digits), "9999999999")

        let line = "  १२  अपील/१२३/२०२६   कखग बनाम चछज   अभि. शर्मा | । ॥"
        let masked = LayoutMask.mask(line)

        XCTAssertEqual(masked.count, line.count)
        XCTAssertTrue(masked.allSatisfy { !$0.isLetter || $0 == "x" },
                      "masked Devanagari line must contain no letter other than x: \(masked)")
        XCTAssertTrue(masked.allSatisfy { !$0.isNumber || $0 == "9" },
                      "masked Devanagari line must contain no digit other than 9: \(masked)")

        for (orig, mask) in zip(line, masked) {
            if !orig.isLetter && !orig.isNumber {
                XCTAssertEqual(mask, orig, "separators and Devanagari danda must remain in place")
            }
        }
    }

    func testEmptyAndBlankLines() {
        XCTAssertEqual(LayoutMask.mask(""), "")
        XCTAssertEqual(LayoutMask.mask("    "), "    ")
    }
}
