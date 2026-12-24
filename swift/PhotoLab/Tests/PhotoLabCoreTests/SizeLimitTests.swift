import XCTest
@testable import PhotoLabCore

/// Only sizes are worked out here: a test that rendered these pictures would need the memory the limit protects.
final class SizeLimitTests: XCTestCase {
    func testPixelCountDoesNotOverflow() {
        XCTAssertTrue(Renderer.fits(15_000, 10_000, limit: Renderer.maxPixels))
        XCTAssertFalse(Renderer.fits(15_001, 10_000, limit: Renderer.maxPixels))
        XCTAssertFalse(Renderer.fits(.max, 2, limit: Renderer.maxPixels))
        XCTAssertFalse(Renderer.fits(1 << 32, 1 << 32, limit: Renderer.maxPixels))    // wraps round to 0
        XCTAssertFalse(Renderer.fits(0, 10, limit: Renderer.maxPixels))
        XCTAssertFalse(Renderer.fits(-3, -3, limit: Renderer.maxPixels))
    }

    func testThinPhotoOnATallCanvasIsTooLarge() {
        XCTAssertThrowsError(try Renderer.canvasSize(72_089, 6_555, .fixed(w: 4, h: 5))) {    // 65,535 x 1, 10 % border
            guard case RenderError.canvasTooLarge = $0 else { return XCTFail("\($0)") }
        }
    }

    func testOrdinaryPhotosAndPanoramasKeepWorking() throws {
        for ratio in [Ratio.even, .fixed(w: 1, h: 1), .fixed(w: 4, h: 5), .fixed(w: 9, h: 16), .fixed(w: 16, h: 9)] {
            XCTAssertNoThrow(try Renderer.canvasSize(18_371, 14_289, ratio))      // 100 MP, the widest border
            XCTAssertNoThrow(try Renderer.canvasSize(24_000, 12_000, ratio))      // 16,000 x 4,000, the widest border
        }
        XCTAssertTrue(try Renderer.canvasSize(17_600, 5_600, .fixed(w: 4, h: 5)) == (17_600, 22_000))
    }

    private let none = Resources(logosDir: URL(fileURLWithPath: "/nonexistent"), fontsDir: URL(fileURLWithPath: "/nonexistent"))

    private func footer(_ text: String) throws -> FooterSpec {
        try XCTUnwrap(FooterSpec(options: ["footer": true, "footer_layout": "split", "footer_custom_text": text],
                                 info: PhotoInfo(), resources: none))
    }

    func testAnOversizedFooterPieceIsAnErrorNotAMissingFooter() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        func render(_ text: String, limit: Int) throws -> [Piece?]? {
            try FooterRenderer(spec: footer(text), resources: none, space: space, onDark: false, maxPixels: limit)
                .render(baseBand: 100)
        }
        XCTAssertNotNil(try render("Sample text", limit: FooterRenderer.maxPixels))
        XCTAssertNil(try render("", limit: 100))                                 // nothing to show is no error
        XCTAssertThrowsError(try render("Sample text", limit: 100)) {
            guard case RenderError.footerTooLarge = $0 else { return XCTFail("\($0)") }
        }
    }

    /// 65,535 x 1 needs only 256 KB itself; the canvas is refused before the footer (a 2,000 px font) is drawn.
    func testTheCanvasIsCheckedBeforeTheFooterIsDrawn() throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 65_535, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        var o = RenderOptions()
        o.ratio = .fixed(w: 4, h: 5)
        XCTAssertThrowsError(try Renderer.render(XCTUnwrap(ctx.makeImage()), options: o, footer: footer("Sample text"),
                                                 resources: none)) {
            guard case RenderError.canvasTooLarge = $0 else { return XCTFail("\($0)") }
        }
    }
}
