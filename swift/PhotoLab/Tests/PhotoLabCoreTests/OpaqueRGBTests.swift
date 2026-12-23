import CoreGraphics
import XCTest
@testable import PhotoLabCore

/// Grey and transparent photos come out as the reference renderer makes them: grey stays grey, clear becomes white.
final class OpaqueRGBTests: XCTestCase {
    private func photo(_ space: CFString, _ info: CGImageAlphaInfo, grey: CGFloat, alpha: CGFloat) throws -> CGImage {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: space)!, bitmapInfo: info.rawValue))
        ctx.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: alpha))
        ctx.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        return try XCTUnwrap(ctx.makeImage())
    }

    /// The middle pixel of the JPEG an export writes.
    private func centre(_ image: CGImage) throws -> [Int] {
        let data = try Renderer.encodeJPEG(image, quality: 0.95)
        let src = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        ctx?.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        return px.prefix(3).map(Int.init)
    }

    func testOriginalRatioWithoutBorder() throws {
        let grey = try photo(CGColorSpace.genericGrayGamma2_2, .none, grey: 0.5, alpha: 1)
        let clear = try photo(CGColorSpace.sRGB, .premultipliedLast, grey: 0, alpha: 0)
        var o = RenderOptions()
        o.ratio = .original
        o.style = .white
        for box in [CGSize(width: 1000, height: 1000), CGSize(width: 30, height: 1000)] {     // full size and reduced
            let g = Renderer.fitted(try Renderer.render(grey, options: o), into: box)
            XCTAssertEqual(g.width, box.width == 30 ? 30 : 60)
            XCTAssertEqual(g.height, box.width == 30 ? 20 : 40)
            for v in try centre(g) { XCTAssertEqual(v, 128, accuracy: 6) }
            for v in try centre(Renderer.fitted(try Renderer.render(clear, options: o), into: box)) {
                XCTAssertEqual(v, 255, accuracy: 2)
            }
        }
    }

    func testClearPartsAreWhiteInEveryStyle() throws {
        let clear = try photo(CGColorSpace.sRGB, .premultipliedLast, grey: 0, alpha: 0)
        for style in FrameStyle.allCases {
            var o = RenderOptions()
            o.ratio = .even
            o.thickness = 20
            o.style = style
            for v in try centre(Renderer.render(clear, options: o)) { XCTAssertEqual(v, 255, accuracy: 2, style.rawValue) }
        }
    }

    func testCanvasLargerThanJPEGAllowsIsTooLarge() throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 65_536, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        XCTAssertThrowsError(try Renderer.encodeJPEG(try XCTUnwrap(ctx.makeImage()), quality: 0.9)) {
            guard case RenderError.tooLarge? = $0 as? RenderError else { return XCTFail("\($0)") }
        }
    }
}
