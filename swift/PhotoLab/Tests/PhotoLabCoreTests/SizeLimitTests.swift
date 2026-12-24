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
            guard case RenderError.tooLarge = $0 else { return XCTFail("\($0)") }
        }
    }

    func testOrdinaryPhotosAndPanoramasKeepWorking() throws {
        for ratio in [Ratio.even, .fixed(w: 1, h: 1), .fixed(w: 4, h: 5), .fixed(w: 9, h: 16), .fixed(w: 16, h: 9)] {
            XCTAssertNoThrow(try Renderer.canvasSize(18_371, 14_289, ratio))      // 100 MP, the widest border
            XCTAssertNoThrow(try Renderer.canvasSize(24_000, 12_000, ratio))      // 16,000 x 4,000, the widest border
        }
        XCTAssertTrue(try Renderer.canvasSize(17_600, 5_600, .fixed(w: 4, h: 5)) == (17_600, 22_000))
    }
}
