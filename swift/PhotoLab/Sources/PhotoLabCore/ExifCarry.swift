import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The capture details of a source photo as an EXIF (APP1) segment for the output. Only a fixed list of camera
/// and exposure tags is kept: never GPS, serial numbers, owner names, maker notes or thumbnails.
public enum ExifCarry {
    nonisolated(unsafe) static let tiffKeys: [CFString] = [kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel]
    nonisolated(unsafe) static let exifKeys: [CFString] = [
        kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized,
        kCGImagePropertyExifOffsetTimeOriginal, kCGImagePropertyExifExposureTime, kCGImagePropertyExifFNumber,
        kCGImagePropertyExifISOSpeedRatings, kCGImagePropertyExifFocalLength, kCGImagePropertyExifFocalLenIn35mmFilm,
        kCGImagePropertyExifLensMake, kCGImagePropertyExifLensModel, kCGImagePropertyExifExposureBiasValue,
        kCGImagePropertyExifExposureProgram, kCGImagePropertyExifMeteringMode, kCGImagePropertyExifFlash,
        kCGImagePropertyExifWhiteBalance, kCGImagePropertyExifSensitivityType,
        kCGImagePropertyExifRecommendedExposureIndex,
    ]

    /// A complete APP1 segment (marker included), or nil when the source has none of the kept tags.
    /// `space` is the output's colour space: the tag must not say sRGB for a Display P3 picture.
    public static func segment(from url: URL, width: Int, height: Int, space: CGColorSpace? = nil) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        return segment(properties: props, width: width, height: height, space: space)
    }

    static func segment(properties props: [CFString: Any], width: Int, height: Int, space: CGColorSpace? = nil) -> Data? {
        let tiffIn = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exifIn = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        var tiff = tiffIn.filter { tiffKeys.contains($0.key) }
        var exif = exifIn.filter { exifKeys.contains($0.key) }
        guard !tiff.isEmpty || !exif.isEmpty else { return nil }
        tiff[kCGImagePropertyTIFFOrientation] = 1                     // the output is already drawn upright

        // ImageIO writes a valid EXIF block for a tiny stand-in picture; its APP1 segment is lifted out
        guard let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let tiny = ctx.makeImage() else { return nil }
        let buffer = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let meta: [CFString: Any] = [kCGImagePropertyTIFFDictionary: tiff, kCGImagePropertyExifDictionary: exif]
        CGImageDestinationAddImage(dest, tiny, meta as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return app1(in: buffer as Data).flatMap { setPixelSize($0, width: width, height: height) }
    }

    /// ImageIO records the stand-in's 8 x 8: write the real size into PixelXDimension / PixelYDimension.
    static func setPixelSize(_ segment: Data, width: Int, height: Int) -> Data? {
        var b = [UInt8](segment)
        let t = 10                                                     // TIFF header after FFE1, length, "Exif\0\0"
        guard b.count > t + 8 else { return nil }
        let little = b[t] == 0x49
        func u16(_ o: Int) -> Int { little ? Int(b[o]) | Int(b[o + 1]) << 8 : Int(b[o]) << 8 | Int(b[o + 1]) }
        func u32(_ o: Int) -> Int { little ? u16(o) | u16(o + 2) << 16 : u16(o) << 16 | u16(o + 2) }
        func put(_ o: Int, _ v: Int, _ type: Int) {
            let bytes = type == 3 ? [v & 0xFF, v >> 8 & 0xFF] : [v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF, v >> 24 & 0xFF]
            for (k, x) in (little ? bytes : bytes.reversed()).enumerated() { b[o + k] = UInt8(x) }
        }
        /// Offset of the entry for `tag` in the IFD at `ifd` (relative to the TIFF header), nil when absent.
        func entry(_ ifd: Int, _ tag: Int) -> Int? {
            guard t + ifd + 2 <= b.count else { return nil }
            let n = u16(t + ifd)
            for k in 0..<n {
                let e = t + ifd + 2 + k * 12
                guard e + 12 <= b.count else { return nil }
                if u16(e) == tag { return e }
            }
            return nil
        }
        guard let ptr = entry(u32(t + 4), 0x8769) else { return segment }     // no EXIF sub-IFD: nothing to fix
        let exifIFD = u32(ptr + 8)
        for (tag, v) in [(0xA002, width), (0xA003, height)] {
            guard let e = entry(exifIFD, tag) else { continue }
            let type = u16(e + 2)
            guard type == 3 || type == 4, u32(e + 4) == 1, type == 4 || v <= 0xFFFF else { continue }
            put(e + 8, v, type)
        }
        return Data(b)
    }

    /// The first APP1 segment that holds EXIF ("Exif\0\0"), marker and length included.
    static func app1(in jpeg: Data) -> Data? {
        let b = [UInt8](jpeg)
        var i = 2
        while i + 4 <= b.count, b[i] == 0xFF {
            let m = b[i + 1]
            if m == 0xDA || m == 0xD9 { break }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard len >= 2, i + 2 + len <= b.count else { break }
            if m == 0xE1, len >= 8, Array(b[(i + 4)..<(i + 10)]) == Array("Exif".utf8) + [0, 0] {
                return Data(b[i..<(i + 2 + len)])
            }
            i += 2 + len
        }
        return nil
    }
}
