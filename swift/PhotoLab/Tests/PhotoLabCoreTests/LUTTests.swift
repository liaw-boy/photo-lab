import CoreGraphics
import XCTest
@testable import PhotoLabCore

final class LUTTests: XCTestCase {
    /// A 2x2x2 table; `map` gives the output for each corner (red changing fastest).
    private func cube(_ map: (Float, Float, Float) -> (Float, Float, Float), header: String = "") -> Data {
        var s = "# made-up test table\nTITLE \"Test\"\n\(header)LUT_3D_SIZE 2\n"
        for b in [Float(0), 1] { for g in [Float(0), 1] { for r in [Float(0), 1] {
            let o = map(r, g, b)
            s += "\(o.0) \(o.1) \(o.2)\n"
        } } }
        return Data(s.utf8)
    }

    private func solid(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> CGImage {
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return ctx.makeImage()!
    }

    private func pixel(_ img: CGImage) -> (Int, Int, Int) {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return withExtendedLifetime(ctx) { (Int(px[0]), Int(px[1]), Int(px[2])) }
    }

    func testALongLineIsNotCutIntoMillionsOfPieces() {
        XCTAssertLessThanOrEqual(CubeLUT.fields(String(repeating: "0 ", count: 10_000)[...]).count, 6)
        XCTAssertEqual(CubeLUT.fields("DOMAIN_MIN 0\t0  0  ").count, 4)         // blanks at the end are no field
    }

    func testParsesSizeOrderAndDigest() throws {
        let lut = try CubeLUT.parse(cube { ($0, $1, $2) })
        XCTAssertEqual(lut.size, 2)
        XCTAssertEqual(lut.rgba.count, 2 * 2 * 2 * 4)
        XCTAssertEqual(Array(lut.rgba[4..<8]), [1, 0, 0, 1])       // second entry: red = 1 (red fastest)
        XCTAssertEqual(lut.digest.count, 64)
        XCTAssertNotEqual(lut.digest, try CubeLUT.parse(cube { (1 - $0, $1, $2) }).digest)
    }

    func testIdentityKeepsAndInvertChangesColours() throws {
        let img = solid(200, 80, 30)
        let same = pixel(try CubeLUT.parse(cube { ($0, $1, $2) }).apply(to: img, intensity: 1))
        XCTAssertEqual(same.0, 200, accuracy: 2); XCTAssertEqual(same.1, 80, accuracy: 2); XCTAssertEqual(same.2, 30, accuracy: 2)

        let invert = try CubeLUT.parse(cube { (1 - $0, 1 - $1, 1 - $2) })
        let inv = pixel(try invert.apply(to: img, intensity: 1))
        XCTAssertEqual(inv.0, 55, accuracy: 3); XCTAssertEqual(inv.1, 175, accuracy: 3); XCTAssertEqual(inv.2, 225, accuracy: 3)

        let none = pixel(try invert.apply(to: img, intensity: 0))
        XCTAssertEqual(none.0, 200, accuracy: 1)
        let half = pixel(try invert.apply(to: img, intensity: 0.5))
        XCTAssertTrue((70...185).contains(half.0), "\(half)")        // a mix of both (blended in linear light)
    }

    func testRejectsBadFiles() {
        func fails(_ text: String, _ want: CubeLUT.ParseError) {
            XCTAssertThrowsError(try CubeLUT.parse(Data(text.utf8))) { XCTAssertEqual($0 as? CubeLUT.ParseError, want, text) }
        }
        fails("0 0 0\n", .noSize)
        fails("LUT_3D_SIZE 65\n", .badSize)
        fails("LUT_3D_SIZE 1\n", .badSize)
        fails("LUT_3D_SIZE 2\nLUT_3D_SIZE 2\n", .badSize)
        fails("LUT_1D_SIZE 16\n", .unsupported("1D"))
        fails("DOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2\nLUT_3D_SIZE 2\n", .unsupported("domain"))
        fails("LUT_3D_SIZE 2\n0 0 0\n", .wrongCount)
        fails("LUT_3D_SIZE 2\nnan 0 0\n", .badNumber(line: 2))
        fails("LUT_3D_SIZE 2\ninf 0 0\n", .badNumber(line: 2))
        fails("LUT_3D_SIZE 2\n0 0\n", .badNumber(line: 2))
        fails("LUT_3D_SIZE 2\n" + String(repeating: "0 0 0\n", count: 9), .wrongCount)
        XCTAssertThrowsError(try CubeLUT.parse(Data(count: CubeLUT.maxFileBytes + 1)))
    }

    func testAcceptsDefaultDomainAndComments() throws {
        XCTAssertNoThrow(try CubeLUT.parse(cube({ ($0, $1, $2) }, header: "DOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1 # ok\n")))
    }

    func testLibraryNamesAndSafeURLs() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lut-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for n in ["Film B.cube", "film a.CUBE", ".hidden.cube", "notes.txt"] {
            try Data("x".utf8).write(to: dir.appendingPathComponent(n))
        }
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("link.cube"),
                                                   withDestinationURL: dir.appendingPathComponent("Film B.cube"))
        XCTAssertEqual(LUTLibrary.names(in: dir), ["film a.CUBE", "Film B.cube"])

        XCTAssertEqual(LUTLibrary.url(for: "Film B.cube", in: dir)?.lastPathComponent, "Film B.cube")
        for bad in ["", "../x.cube", "a/b.cube", ".x.cube", "x.txt", "..", "x\0.cube"] {
            XCTAssertNil(LUTLibrary.url(for: bad, in: dir), bad)
        }
    }

    func testStandardInputRangeIsAccepted() throws {
        XCTAssertEqual(try CubeLUT.parse(cube({ ($0, $1, $2) }, header: "LUT_3D_INPUT_RANGE 0.0 1.0\n")).size, 2)
        for bad in ["LUT_3D_INPUT_RANGE 0 2\n", "LUT_3D_INPUT_RANGE 0\n", "LUT_1D_INPUT_RANGE 0 1\n"] {
            XCTAssertThrowsError(try CubeLUT.parse(cube({ ($0, $1, $2) }, header: bad)), bad)
        }
    }
}
