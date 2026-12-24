import CoreGraphics
import CoreImage
import CryptoKit
import Foundation

/// A 3D colour look-up table read from an Adobe / Resolve `.cube` file (film looks and the like).
/// Only 3D tables over the default 0...1 domain are accepted; files are untrusted, so size and values are checked.
public struct CubeLUT: Sendable {
    public static let maxFileBytes = 16 << 20
    public static let maxSize = 64
    public static let fileExtension = "cube"

    public let size: Int
    /// RGBA float entries, red changing fastest (the order of both `.cube` and Core Image).
    public let rgba: [Float]
    /// SHA-256 of the file: the output signature changes when the table changes, not only its name.
    public let digest: String

    public enum ParseError: Error, Equatable {
        case tooLarge, notText, noSize, badSize, unsupported(String), badNumber(line: Int), wrongCount
    }

    public static func load(url: URL) throws -> CubeLUT { try parse(read(url: url)) }

    /// The file's bytes, at most `maxFileBytes`: links and non-regular files (FIFOs) refused, and a file that grows
    /// after the check is still read only one byte past the limit.
    public static func read(url: URL) throws -> Data {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard (attrs[.type] as? FileAttributeType) == .typeRegular else { throw ParseError.notText }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxFileBytes + 1) ?? Data()
        guard data.count <= maxFileBytes else { throw ParseError.tooLarge }
        return data
    }

    /// The words of a line; no line has more than four, so one of millions is not cut up to its end.
    static func fields(_ line: Substring) -> [Substring] {
        line.split(maxSplits: 5, whereSeparator: { $0 == " " || $0 == "\t" })
    }

    public static func parse(_ data: Data) throws -> CubeLUT {
        guard data.count <= maxFileBytes else { throw ParseError.tooLarge }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw ParseError.notText
        }
        var size = 0
        var values: [Float] = []
        var failure: ParseError?
        var i = 0
        text.enumerateLines { raw, stop in       // line by line: no array of every line up front
            i += 1
            do { try line(raw[...], i - 1) } catch { failure = error as? ParseError; stop = true }
        }
        if let failure { throw failure }
        guard size > 0 else { throw ParseError.noSize }
        guard values.count == size * size * size * 4 else { throw ParseError.wrongCount }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return CubeLUT(size: size, rgba: values, digest: digest)

        func line(_ raw: Substring, _ i: Int) throws {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let parts = fields(line)
            guard let head = parts.first else { return }
            switch head.uppercased() {
            case "TITLE":
                return
            case "LUT_3D_SIZE":
                guard size == 0, parts.count == 2, let n = Int(parts[1]), (2...maxSize).contains(n) else {
                    throw ParseError.badSize
                }
                size = n
                values.reserveCapacity(n * n * n * 4)
            case "LUT_1D_SIZE":
                throw ParseError.unsupported("1D")
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let want: Float = head.uppercased() == "DOMAIN_MIN" ? 0 : 1
                guard parts.count == 4, parts.dropFirst().allSatisfy({ Float($0) == want }) else {
                    throw ParseError.unsupported("domain")
                }
            case "LUT_3D_INPUT_RANGE" where parts.count == 3 && Float(parts[1]) == 0 && Float(parts[2]) == 1:
                return                              // DaVinci Resolve writes the standard range out
            case "LUT_3D_INPUT_RANGE", "LUT_1D_INPUT_RANGE":
                throw ParseError.unsupported("range")
            default:
                guard size > 0 else { throw ParseError.noSize }
                guard parts.count == 3 else { throw ParseError.badNumber(line: i + 1) }
                for p in parts {
                    guard let v = Float(p), v.isFinite else { throw ParseError.badNumber(line: i + 1) }
                    values.append(min(max(v, -1), 2))   // keep out-of-range tables from blowing up the result
                }
                values.append(1)
                guard values.count <= size * size * size * 4 else { throw ParseError.wrongCount }
            }
        }
    }

    /// The photo through the table, mixed with the original by `intensity` (0 = unchanged, 1 = the full look).
    /// The table is read in sRGB, whatever the photo's colour space; the result keeps the photo's space.
    /// Throws when it cannot be applied: a photo without its look must not count as exported.
    public func apply(to image: CGImage, intensity: Double) throws -> CGImage {
        let t = min(1, max(0, intensity))
        guard t > 0 else { return image }
        let input = CIImage(cgImage: image)
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let cube = CIFilter(name: "CIColorCubeWithColorSpace") else { throw RenderError.renderFailed }
        cube.setValue(input, forKey: kCIInputImageKey)
        cube.setValue(size, forKey: "inputCubeDimension")
        cube.setValue(rgba.withUnsafeBufferPointer { Data(buffer: $0) }, forKey: "inputCubeData")
        cube.setValue(srgb, forKey: "inputColorSpace")
        guard var out = cube.outputImage else { throw RenderError.renderFailed }
        if t < 1 {
            guard let mix = CIFilter(name: "CIDissolveTransition") else { throw RenderError.renderFailed }
            mix.setValue(input, forKey: kCIInputImageKey)
            mix.setValue(out, forKey: kCIInputTargetImageKey)
            mix.setValue(t, forKey: kCIInputTimeKey)
            guard let mixed = mix.outputImage else { throw RenderError.renderFailed }
            out = mixed
        }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? srgb
        guard let result = Renderer.ciContext.createCGImage(out, from: input.extent, format: .RGBA8, colorSpace: space)
        else { throw RenderError.renderFailed }
        return result
    }
}

/// `.cube` files in the user's LUT folder, by file name.
public enum LUTLibrary {
    /// File names (with extension) of the tables directly inside `dir`, sorted; hidden files and links skipped.
    public static func names(in dir: URL) -> [String] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return items.filter { u in
            guard u.pathExtension.lowercased() == CubeLUT.fileExtension else { return false }
            let v = try? u.resourceValues(forKeys: Set(keys))
            return v?.isRegularFile == true && v?.isSymbolicLink != true
        }
        .map(\.lastPathComponent)
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The file for a stored name, or nil when the name could leave the folder (it comes from settings / styles).
    public static func url(for name: String, in dir: URL) -> URL? {
        // a downloaded pack file: "film/<known folder>/<file>.cube", nothing else with a slash
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3, parts[0] == LUTPack.root, LUTPack.folders.contains(parts[1]),
           let file = url(for: parts[2], in: dir.appendingPathComponent(parts[0]).appendingPathComponent(parts[1])) {
            return file
        }
        guard !name.isEmpty, name.count <= 255, !name.contains("/"), !name.contains("\0"), !name.hasPrefix("."),
              (name as NSString).pathExtension.lowercased() == CubeLUT.fileExtension else { return nil }
        return dir.appendingPathComponent(name, isDirectory: false)
    }
}
