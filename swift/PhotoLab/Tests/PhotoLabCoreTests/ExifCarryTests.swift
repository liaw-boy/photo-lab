import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import PhotoLabCore

final class ExifCarryTests: XCTestCase {
    private func image(_ w: Int, _ h: Int) -> CGImage {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }

    private func props(_ data: Data) -> [CFString: Any] {
        let src = CGImageSourceCreateWithData(data as CFData, nil)!
        return CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
    }

    /// A made-up camera photo carrying location, serial and owner details that must not be copied.
    private func source() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("IMG_1234-\(UUID().uuidString).jpg")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        let meta: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "TestMaker", kCGImagePropertyTIFFModel: "Cam X1",
                                             kCGImagePropertyTIFFOrientation: 6, kCGImagePropertyTIFFArtist: "Someone"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifFNumber: 2.8, kCGImagePropertyExifExposureTime: 0.004,
                                             kCGImagePropertyExifISOSpeedRatings: [400],
                                             kCGImagePropertyExifDateTimeOriginal: "2025:05:01 10:20:30",
                                             kCGImagePropertyExifLensModel: "Test 35mm F1.8",
                                             kCGImagePropertyExifBodySerialNumber: "SN0000001",
                                             kCGImagePropertyExifCameraOwnerName: "Owner"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 25.0, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 121.5, kCGImagePropertyGPSLongitudeRef: "E"],
        ]
        CGImageDestinationAddImage(dest, image(60, 40), meta as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    /// A picture our own encoder does not take (grey here) goes through ImageIO: the capture details still belong in it.
    func testFallbackEncoderKeepsTheCaptureTags() throws {
        let url = try source()
        defer { try? FileManager.default.removeItem(at: url) }
        let grey = try XCTUnwrap(CGContext(data: nil, width: 30, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!,
                                           bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage())
        XCTAssertNil(JPEGEncoder.encode(grey, quality: 90, comment: nil))
        let data = try Renderer.encodeJPEG(grey, quality: 0.9, signature: "0123456789abcdef",
                                           exif: ExifCarry.segment(from: url, width: 30, height: 40))
        let exif = props(data)[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertEqual(exif[kCGImagePropertyExifFNumber] as? Double, 2.8)
        XCTAssertEqual(data[2...3], Data([0xFF, 0xFE]), "the comment stays first")
        var rest = data
        var blocks = 0
        while let seg = ExifCarry.app1(in: rest), let at = rest.range(of: seg) { rest.removeSubrange(at); blocks += 1 }
        XCTAssertEqual(blocks, 1, "one EXIF block")
    }

    func testKeepsCaptureTagsOnlyAndSignatureStillReadable() throws {
        let url = try source()
        defer { try? FileManager.default.removeItem(at: url) }
        let seg = try XCTUnwrap(ExifCarry.segment(from: url, width: 300, height: 400))
        let data = try Renderer.encodeJPEG(image(300, 400), quality: 0.9, signature: "0123456789abcdef",
                                           source: "fedcba9876543210", exif: seg)
        let p = props(data)
        let tiff = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertEqual(tiff[kCGImagePropertyTIFFModel] as? String, "Cam X1")
        XCTAssertEqual(tiff[kCGImagePropertyTIFFOrientation] as? Int, 1)
        XCTAssertNil(tiff[kCGImagePropertyTIFFArtist])
        XCTAssertEqual(exif[kCGImagePropertyExifFNumber] as? Double, 2.8)
        XCTAssertEqual(exif[kCGImagePropertyExifLensModel] as? String, "Test 35mm F1.8")
        XCTAssertEqual(exif[kCGImagePropertyExifPixelXDimension] as? Int, 300)
        XCTAssertNil(exif[kCGImagePropertyExifBodySerialNumber])
        XCTAssertNil(exif[kCGImagePropertyExifCameraOwnerName])
        XCTAssertNil(p[kCGImagePropertyGPSDictionary])

        let out = FileManager.default.temporaryDirectory.appendingPathComponent("IMG_1234_ig-\(UUID().uuidString).jpg")
        try data.write(to: out)
        defer { try? FileManager.default.removeItem(at: out) }
        let info = try XCTUnwrap(OutputSignature.read(at: out))
        XCTAssertEqual(info.signature, "0123456789abcdef")
        XCTAssertEqual(info.source, "fedcba9876543210")
        XCTAssertTrue(info.complete)
    }

    func testColourSpaceTagFollowsTheOutput() throws {
        let url = try source()
        defer { try? FileManager.default.removeItem(at: url) }
        for (name, tag) in [(CGColorSpace.sRGB, 1), (CGColorSpace.displayP3, nil)] as [(CFString, Int?)] {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: 30, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: try XCTUnwrap(CGColorSpace(name: name)),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            let img = try XCTUnwrap(ctx.makeImage())
            let seg = try XCTUnwrap(ExifCarry.segment(from: url, width: 30, height: 40, space: img.colorSpace))
            let p = props(try Renderer.encodeJPEG(img, quality: 0.9, signature: "0123456789abcdef",
                                                  source: "fedcba9876543210", exif: seg))
            let exif = try XCTUnwrap(p[kCGImagePropertyExifDictionary] as? [CFString: Any])
            XCTAssertEqual(exif[kCGImagePropertyExifColorSpace] as? Int, tag, "\(name)")
            XCTAssertEqual(exif[kCGImagePropertyExifFNumber] as? Double, 2.8)
            XCTAssertEqual(exif[kCGImagePropertyExifPixelXDimension] as? Int, 30)
        }
    }

    func testNoTagsNoSegment() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString).png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image(10, 10), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNil(ExifCarry.segment(from: url, width: 10, height: 10))
    }

    func testMalformedSegmentsDoNotCrashOrCorrupt() throws {
        XCTAssertNil(ExifCarry.app1(in: Data([0xFF, 0xD8, 0xFF, 0xE1, 0x00])))
        XCTAssertNil(ExifCarry.app1(in: Data([0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 0x45])))
        XCTAssertNil(ExifCarry.setPixelSize(Data(repeating: 0, count: 12), width: 10, height: 10))
        var junk = Data([0xFF, 0xE1, 0x00, 0x20]) + Data("Exif".utf8) + Data([0, 0, 0x49, 0x49, 0x2A, 0, 0xFF, 0xFF, 0xFF, 0x7F])
        junk += Data(repeating: 0xEE, count: 20)
        XCTAssertNotNil(ExifCarry.setPixelSize(junk, width: 10, height: 10))      // bad offsets: left as it is
        // a segment whose length field lies is not written into the output
        let bad = Data([0xFF, 0xE1, 0x00, 0x40, 0x45])
        let data = try Renderer.encodeJPEG(image(8, 8), quality: 0.9, exif: bad)
        XCTAssertNil(data.range(of: Data([0xFF, 0xE1])))
    }
}

final class PhoneLensTests: XCTestCase {
    func testIPhoneLensNames() {
        func f(_ s: String, _ eq: Double?) -> String? { ExifReader.phoneLens(s, equivalent: eq)?.lens }
        XCTAssertEqual(f("iPhone 13 Pro back triple camera 9mm f/2.8", 77), "77mm f/2.8")
        XCTAssertEqual(f("iPhone 13 Pro back triple camera 5.7mm f/1.5", 26), "26mm f/1.5")
        XCTAssertEqual(f("iPhone 13 Pro back triple camera 1.57mm f/1.8", 13), "13mm f/1.8")
        XCTAssertEqual(f("iPhone 13 Pro front TrueDepth camera 2.71mm f/2.2", 23), "23mm f/2.2")
        XCTAssertEqual(ExifReader.phoneLens("iPhone 13 Pro back triple camera 9mm f/2.8", equivalent: 77)?.focal, "77mm")
        XCTAssertNil(f("FE 35mm F1.8", 35))                                       // camera lenses stay as they are
        XCTAssertNil(f("iPhone 13 Pro back triple camera 9mm f/2.8", nil))        // no equivalent: keep the original
    }
}
