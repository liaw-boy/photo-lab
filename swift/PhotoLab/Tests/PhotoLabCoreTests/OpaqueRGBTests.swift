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
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        let px = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        return withExtendedLifetime(ctx) { (0..<3).map { Int(px[$0]) } }
    }

    /// A look is applied first, the white comes under it: an inverting table must not turn the clear parts black.
    func testClearPartsStayWhiteUnderALook() throws {
        var table = "LUT_3D_SIZE 2\n"
        for b in [1, 0] { for g in [1, 0] { for r in [1, 0] { table += "\(r) \(g) \(b)\n" } } }
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 40))              // left: white; the rest is clear
        let photo = try XCTUnwrap(ctx.makeImage())
        for amount in [1, 0.5] {
            var o = RenderOptions()
            o.ratio = .original
            o.style = .white
            o.lut = try CubeLUT.parse(Data(table.utf8))
            o.lutIntensity = amount
            let out = try Renderer.render(photo, options: o)
            for v in try centre(out) { XCTAssertEqual(v, 255, accuracy: 2, "clear, \(amount)") }
            for v in try centre(try XCTUnwrap(out.cropping(to: CGRect(x: 0, y: 0, width: 16, height: 40)))) {
                XCTAssertLessThan(v, 220, "the white part is inverted, \(amount)")
            }
        }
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
