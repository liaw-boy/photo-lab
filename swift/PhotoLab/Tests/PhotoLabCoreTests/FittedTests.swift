import CoreGraphics
import XCTest
@testable import PhotoLabCore

final class FittedTests: XCTestCase {
    private func image(_ w: Int, _ h: Int) -> CGImage {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }

    func testWidthOnlyBoxKeepsAspectAndNeverEnlarges() {
        let box = CGSize(width: 1080, height: CGFloat.infinity)
        let wide = Renderer.fitted(image(3000, 2000), into: box)
        XCTAssertEqual([wide.width, wide.height], [1080, 720])
        let tall = Renderer.fitted(image(1600, 2000), into: box)
        XCTAssertEqual([tall.width, tall.height], [1080, 1350])
        let small = Renderer.fitted(image(800, 1000), into: box)
        XCTAssertEqual([small.width, small.height], [800, 1000])
        let full = Renderer.fitted(image(3000, 2000), into: CGSize(width: CGFloat.infinity, height: .infinity))
        XCTAssertEqual(full.width, 3000)
    }
}
