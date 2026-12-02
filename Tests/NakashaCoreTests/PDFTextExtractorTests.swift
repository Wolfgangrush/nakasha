import XCTest
import CoreGraphics
import PDFKit
@testable import NakashaCore

final class PDFTextExtractorTests: XCTestCase {

    func testTransformMapsAllRotationsWithinUprightBounds() {
        let media = CGRect(x: 0, y: 0, width: 595, height: 842)
        let glyph = CGRect(x: 50, y: 100, width: 10, height: 12)

        let r0 = PDFTextExtractor.transform(rect: glyph, rotation: 0, page: media)
        XCTAssertEqual(r0, glyph)

        let r90 = PDFTextExtractor.transform(rect: glyph, rotation: 90, page: media)
        XCTAssertEqual(r90.minX, 100, accuracy: 0.01)
        XCTAssertEqual(r90.minY, 595 - 60, accuracy: 0.01)
        XCTAssertEqual(r90.width, 12, accuracy: 0.01)
        XCTAssertEqual(r90.height, 10, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(r90.minY, 0)
        XCTAssertLessThanOrEqual(r90.maxY, 595)

        let r180 = PDFTextExtractor.transform(rect: glyph, rotation: 180, page: media)
        XCTAssertEqual(r180.minX, 595 - 60, accuracy: 0.01)
        XCTAssertEqual(r180.minY, 842 - 112, accuracy: 0.01)

        let r270 = PDFTextExtractor.transform(rect: glyph, rotation: 270, page: media)
        XCTAssertEqual(r270.minX, 842 - 112, accuracy: 0.01)
        XCTAssertEqual(r270.minY, 50, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(r270.minX, 0)
        XCTAssertLessThanOrEqual(r270.maxX, 842)
    }

    func testTransformAccountsForNonZeroMediaBoxOrigin() {
        let media = CGRect(x: 10, y: 20, width: 595, height: 842)
        let glyph = CGRect(x: 20, y: 30, width: 8, height: 10)

        let r0 = PDFTextExtractor.transform(rect: glyph, rotation: 0, page: media)
        XCTAssertEqual(r0, CGRect(x: 10, y: 10, width: 8, height: 10))

        let r90 = PDFTextExtractor.transform(rect: glyph, rotation: 90, page: media)
        XCTAssertEqual(r90.minX, 10, accuracy: 0.01)
        XCTAssertEqual(r90.minY, 595 - 18, accuracy: 0.01)

        let r270 = PDFTextExtractor.transform(rect: glyph, rotation: 270, page: media)
        XCTAssertEqual(r270.minX, 842 - 20, accuracy: 0.01)
        XCTAssertEqual(r270.minY, 10, accuracy: 0.01)
    }

    func testRotated90And270PDFPagesPreserveLineOrder() throws {
        let url = try makeRotatedPDF()
        defer { try? FileManager.default.removeItem(at: url) }

        let pages = try PDFTextExtractor.pages(of: url)
        XCTAssertEqual(pages.count, 2)
        XCTAssertTrue(pages[0].hasTextLayer)
        XCTAssertTrue(pages[1].hasTextLayer)

        let p1 = pages[0].lines.map(\.trimmed)
        XCTAssertEqual(p1.count, 2, "expected 2 lines on 90-degree page, got \(p1)")
        XCTAssertTrue(p1[0].contains("TOP LINE 90"))
        XCTAssertTrue(p1[1].contains("BOTTOM LINE 90"))

        let p2 = pages[1].lines.map(\.trimmed)
        XCTAssertEqual(p2.count, 2, "expected 2 lines on 270-degree page, got \(p2)")
        XCTAssertTrue(p2[0].contains("TOP LINE 270"))
        XCTAssertTrue(p2[1].contains("BOTTOM LINE 270"))
    }

    private func makeRotatedPDF() throws -> URL {
        let baseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nakasha-rot-raw-\(UUID().uuidString).pdf")
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nakasha-rot-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: baseURL) }

        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: baseURL as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw XCTSkip("could not create PDF context")
        }

        let font = CTFontCreateWithName("Courier" as CFString, 12, nil)
        func draw(_ s: String, at point: CGPoint) {
            let attr = NSAttributedString(string: s, attributes: [.font: font])
            let line = CTLineCreateWithAttributedString(attr as CFAttributedString)
            ctx.textPosition = point
            CTLineDraw(line, ctx)
        }

        // Page 1: drawn for /Rotate 90 (upright 842x595 -> x = 595 - y', y = x')
        ctx.beginPDFPage(nil)
        ctx.saveGState()
        ctx.translateBy(x: 595, y: 0)
        ctx.rotate(by: .pi / 2)
        draw("TOP LINE 90", at: CGPoint(x: 40, y: 500))
        draw("BOTTOM LINE 90", at: CGPoint(x: 40, y: 470))
        ctx.restoreGState()
        ctx.endPDFPage()

        // Page 2: drawn for /Rotate 270 (upright 842x595 -> x = y', y = 842 - x')
        ctx.beginPDFPage(nil)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: 842)
        ctx.rotate(by: -.pi / 2)
        draw("TOP LINE 270", at: CGPoint(x: 40, y: 500))
        draw("BOTTOM LINE 270", at: CGPoint(x: 40, y: 470))
        ctx.restoreGState()
        ctx.endPDFPage()

        ctx.closePDF()

        guard let doc = PDFDocument(url: baseURL),
              let p0 = doc.page(at: 0),
              let p1 = doc.page(at: 1) else {
            throw XCTSkip("could not reopen generated PDF")
        }
        p0.rotation = 90
        p1.rotation = 270
        doc.write(to: outURL)
        return outURL
    }
}
