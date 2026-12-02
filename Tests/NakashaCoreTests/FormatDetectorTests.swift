import XCTest
import CoreGraphics
@testable import NakashaCore

final class FormatDetectorTests: XCTestCase {

    func testFormatDetectorSelectsExpectedParsers() throws {
        let hcba = try Fixture.lines(Fixture.hcba)
        XCTAssertEqual(FormatDetector.best(for: hcba).name, BarBoardParser().name)

        let causelist = try Fixture.lines(Fixture.causelist)
        XCTAssertEqual(FormatDetector.best(for: causelist).name, MainCauselistParser().name)

        let genericText = """
        GENERIC BENCH LIST
        1   WP/101/2091   ALPHA vs BETA         A. B. COUNSEL
        2   WP/102/2091   GAMMA vs DELTA        C. D. COUNSEL
        """
        let generic = LayoutGrid.lines(fromPlainText: genericText)
        XCTAssertEqual(FormatDetector.best(for: generic).name, GenericBoardParser().name)
    }

    func testGenericBoardParserIsolatesMatterRowsAndStripsSerialAndCaseNumber() {
        let text = """
        SPECIAL TRIBUNAL BENCH
        All advocates are requested to file memo of appearance before 10:30 AM.
        1   WP/101/2091   ALPHA vs BETA       A. B. COUNSEL
        2   WP/102/2091   GAMMA vs DELTA      C. D. COUNSEL
        3   WP/103/2091   EPSILON vs ZETA     E. F. COUNSEL
        4   WP/104/2091   THETA vs IOTA       G. H. COUNSEL
        """
        let lines = LayoutGrid.lines(fromPlainText: text)
        let board = GenericBoardParser().parse(lines: lines, sourceName: "generic")
        XCTAssertEqual(board.rows.count, 4)
        XCTAssertEqual(board.rows[0].serial, "1")
        XCTAssertEqual(board.rows[0].caseNumber, "WP/101/2091")
        XCTAssertEqual(board.rows[0].caseName, "ALPHA vs BETA")
        XCTAssertEqual(board.rows[0].counsels, "A. B. COUNSEL")
    }

    func testBoardServiceEmitsFallbackWarningAndForwardsIncludeSerialToCSV() throws {
        let pdfURL = try makeGenericPDF()
        let csvURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nakasha-generic-\(UUID().uuidString).csv")
        defer {
            try? FileManager.default.removeItem(at: pdfURL)
            try? FileManager.default.removeItem(at: csvURL)
        }

        let input = BoardService.Input(pdfURLs: [pdfURL],
                                       watchedNamesText: "",
                                       showSerial: false)
        let result = try BoardService().run(input)
        XCTAssertEqual(result.boards.first?.formatName, GenericBoardParser().name)
        XCTAssertTrue(result.warnings.contains { $0.contains("not in the two known formats") },
                      "fallback to GenericBoardParser must emit a warning, got: \(result.warnings)")

        try BoardService().writeCSV(result, to: csvURL, includeSerial: input.showSerial)
        let csv = try String(contentsOf: csvURL, encoding: .utf8)
        let header = csv.components(separatedBy: "\r\n")[0]
        XCTAssertFalse(header.contains("\"Sr.\""), "includeSerial=false must omit Sr. column")
        XCTAssertTrue(header.hasPrefix("\"Court\",\"Case No.\""))
    }

    private func makeGenericPDF() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nakasha-generic-\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw XCTSkip("could not create PDF context")
        }

        let font = CTFontCreateWithName("Courier" as CFString, 10, nil)
        let rows = [
            "SPECIAL TRIBUNAL BENCH",
            "1   WP/101/2091   ALPHA vs BETA       A. B. COUNSEL",
            "2   WP/102/2091   GAMMA vs DELTA      C. D. COUNSEL",
            "3   WP/103/2091   EPSILON vs ZETA     E. F. COUNSEL",
            "4   WP/104/2091   THETA vs IOTA       G. H. COUNSEL",
        ]
        ctx.beginPDFPage(nil)
        for (i, lineText) in rows.enumerated() {
            let attr = NSAttributedString(string: lineText, attributes: [.font: font])
            let ctLine = CTLineCreateWithAttributedString(attr as CFAttributedString)
            ctx.textPosition = CGPoint(x: 36, y: 780 - CGFloat(i) * 18)
            CTLineDraw(ctLine, ctx)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }
}
