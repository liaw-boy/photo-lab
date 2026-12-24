import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Photo + border -> new image. Mirrors `build_canvas` of the Python renderer (no footer yet).
public enum Renderer {
    static let padDivisor = 200.0
    static let maxPixels = 150_000_000
    /// Pixels of a finished canvas (4 bytes each, so 4 GB): room for a 100 MP photo or a 64 MP panorama on any ratio.
    static let maxCanvasPixels = 1 << 30
    static let acceptedTypes: Set<String> = ["public.jpeg", "public.png", "public.tiff", "public.heic", "public.heif"]
    // CIContext is safe to share between threads; older SDKs (CI) do not mark it Sendable.
    nonisolated(unsafe) static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// Whether a picture of `w` x `h` has at most `limit` pixels; sides so long that the product overflows do not.
    static func fits(_ w: Int, _ h: Int, limit: Int) -> Bool {
        let (pixels, overflow) = w.multipliedReportingOverflow(by: h)
        return w > 0 && h > 0 && !overflow && pixels <= limit
    }

    // MARK: loading

    /// Decodes a JPEG / PNG / TIFF / HEIC with its EXIF orientation applied, at full resolution.
    public static func load(url: URL) throws -> CGImage {
        guard url.isFileURL,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(src) > 0 else { throw RenderError.unreadable }
        guard let type = CGImageSourceGetType(src) as String?, acceptedTypes.contains(type) else {
            throw RenderError.unsupported
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let pw = props[kCGImagePropertyPixelWidth] as? Int,
              let ph = props[kCGImagePropertyPixelHeight] as? Int else { throw RenderError.unreadable }
        guard fits(pw, ph, limit: maxPixels) else { throw RenderError.tooLarge }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,        // applies the EXIF orientation
            kCGImageSourceThumbnailMaxPixelSize: max(pw, ph),         // = full size, never scaled
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            throw RenderError.unreadable
        }
        return img
    }

    // MARK: rendering

    private static func isOpaqueRGB(_ photo: CGImage) -> Bool {
        photo.colorSpace?.model == .rgb && [.none, .noneSkipFirst, .noneSkipLast].contains(photo.alphaInfo)
    }

    /// Grey, CMYK and transparent photos as plain RGB, on white (the reference renderer's `_to_rgb`); others as they are.
    static func opaqueRGB(_ photo: CGImage) throws -> CGImage {
        if isOpaqueRGB(photo) { return photo }
        let space = photo.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let box = CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
        guard let ctx = CGContext(data: nil, width: photo.width, height: photo.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw RenderError.renderFailed }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(box)
        ctx.draw(photo, in: box)
        guard let out = ctx.makeImage() else { throw RenderError.renderFailed }
        return out
    }

    /// Python's `round()` (half to even), so that the geometry matches the reference renderer pixel for pixel.
    static func rnd(_ v: Double) -> Int { Int(v.rounded(.toNearestOrEven)) }

    public static func render(_ photo: CGImage, options o: RenderOptions, footer: FooterSpec? = nil,
                              resources: Resources? = nil) throws -> CGImage {
        // Core Image hands back a format with alpha for every photo: one that had none before needs no second copy
        let solid = isOpaqueRGB(photo)
        let looked = try o.lut.map { try $0.apply(to: photo, intensity: o.lutIntensity) } ?? photo
        let photo = solid ? looked : try opaqueRGB(looked)
        let w = photo.width, h = photo.height
        let longEdge = max(w, h)
        let space = photo.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!

        var ratio = o.ratio
        if case .original = ratio { ratio = .even }                       // a styled frame needs a border to live in
        let thickness = min(50, max(0, o.thickness))
        let pad = rnd(Double(longEdge) * thickness / padDivisor)
        // a canvas too large without the footer is refused before the footer is drawn (原始 may need no canvas at all)
        if case .original = o.ratio {} else { _ = try canvasSize(w + 2 * pad, h + 2 * pad, ratio) }

        // footer pieces first: their height decides the size of the strip under the photo
        let baseBand = rnd(Double(longEdge) * 0.075)
        var bandH = baseBand
        var parts: [Piece?]?
        if let footer, let resources {
            bandH = rnd(Double(baseBand) * footer.heightScale)
            let fr = FooterRenderer(spec: footer, resources: resources, space: space, onDark: o.style.isBlur)
            parts = try fr.render(baseBand: baseBand)
        }
        if case .original = o.ratio, parts == nil, o.style == .white { return photo }
        var fh = parts != nil ? bandH : 0
        if let parts {                    // grow the strip when the text block is taller than the default band
            let need = parts.compactMap { $0?.height }.max() ?? 0
            fh = max(fh, need + rnd(Double(bandH) * 0.6) - pad)
        }
        let bw = w + 2 * pad, bh = h + 2 * pad + fh
        let (cw, ch) = try canvasSize(bw, bh, ratio)

        let info = CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: info) else { throw RenderError.renderFailed }
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        if o.style.isBlur { try drawBlurBackground(ctx, photo, cw, ch, space) }

        let ox = (cw - bw) / 2, oy = (ch - bh) / 2
        let px = ox + pad, py = oy + pad                                  // top-left coordinates
        let rect = CGRect(x: px, y: ch - py - h, width: w, height: h)     // CG is bottom-left based

        switch o.style {
        case .white:
            ctx.draw(photo, in: rect)
        case .blurSquare:
            drawShadow(ctx, rect, radius: 0, longEdge: longEdge, opacity: 0.50)
            ctx.draw(photo, in: rect)
        case .rounded, .blur:
            let c = min(0.08, max(0.001, o.corner.isFinite ? o.corner : 0.012))
            let r = max(2, rnd(Double(longEdge) * c))
            drawShadow(ctx, rect, radius: r, longEdge: longEdge, opacity: o.style.isBlur ? 0.50 : 0.22)
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: CGFloat(r), cornerHeight: CGFloat(r), transform: nil))
            ctx.clip()
            ctx.draw(photo, in: rect)
            ctx.restoreGState()
        }
        if let parts, let resources, let footer {
            let fr = FooterRenderer(spec: footer, resources: resources, space: space, onDark: o.style.isBlur)
            placeFooter(fr, parts, in: ctx, canvasHeight: ch, px: px, py: py, w: w, h: h, pad: pad, fh: fh,
                        baseBand: baseBand)
        }
        guard let out = ctx.makeImage() else { throw RenderError.renderFailed }
        return out
    }

    /// The framed photo's size widened or heightened to `ratio`. A long thin photo on 4:5 would ask for tens of GB.
    static func canvasSize(_ bw: Int, _ bh: Int, _ ratio: Ratio) throws -> (Int, Int) {
        var cw = bw, ch = bh
        if case let .fixed(rw, rh) = ratio {
            let target = Double(rw) / Double(rh)
            if Double(cw) / Double(ch) < target { cw = rnd(Double(ch) * target) } else { ch = rnd(Double(cw) / target) }
        }
        guard fits(cw, ch, limit: maxCanvasPixels) else { throw RenderError.canvasTooLarge }
        return (cw, ch)
    }

    /// Top edge of each block, centred on `mid`. Blocks with the same number of text lines are centred as one, on a
    /// common baseline: centring each by its own height would let a "p" or a logo in one of them shift its lines.
    static func tops(_ parts: [Piece?], mid: Double) -> [Int] {
        parts.map { part in
            guard let p = part else { return 0 }
            let peers = p.lines == 0 ? [p] : parts.compactMap { $0 }.filter { $0.lines == p.lines }
            let above = peers.map { $0.height - $0.descent }.max()!, below = peers.map(\.descent).max()!
            return rnd(mid - Double(above + below) / 2) + above - (p.height - p.descent)
        }
    }

    /// Footer pieces under the photo: one centred, or left + right (+ a centre block in the free space).
    static func placeFooter(_ fr: FooterRenderer, _ parts: [Piece?], in ctx: CGContext, canvasHeight ch: Int, px: Int,
                            py: Int, w: Int, h: Int, pad: Int, fh: Int, baseBand: Int) {
        let yMid = Double(py + h) + Double(pad + fh) / 2          // centre of the strip under the photo
        let gapMid = rnd(Double(baseBand) * 0.5)
        if parts.count == 1 {
            guard var p = parts[0] else { return }
            if p.width > w, let q = fr.resized(p, w, max(1, rnd(Double(p.height) * Double(w) / Double(p.width)))) { p = q }
            fr.draw(p, in: ctx, x: px + (w - p.width) / 2, y: tops([p], mid: yMid)[0], canvasHeight: ch)
            return
        }
        var left = parts[0], right = parts[1]
        var centre: Piece? = parts.count > 2 ? parts[2] : nil
        let widths = [left, right, centre].compactMap { $0?.width }
        let total = widths.reduce(0, +) + gapMid * (widths.count - 1)
        let s = total > 0 ? min(1.0, Double(w) / Double(total)) : 1.0
        func fit(_ p: Piece?) -> Piece? {
            guard let p, s < 1 else { return p }
            return fr.resized(p, max(1, rnd(Double(p.width) * s)), max(1, rnd(Double(p.height) * s))) ?? p
        }
        left = fit(left); right = fit(right); centre = fit(centre)
        let y = tops([left, right, centre], mid: yMid)
        if let l = left { fr.draw(l, in: ctx, x: px, y: y[0], canvasHeight: ch) }
        if let r = right { fr.draw(r, in: ctx, x: px + w - r.width, y: y[1], canvasHeight: ch) }
        if let c = centre {                       // middle of the free space between the two blocks
            let lend = px + (left?.width ?? 0)
            let rstart = px + w - (right?.width ?? 0)
            var cx = (lend + rstart - c.width) / 2
            cx = min(max(cx, lend), max(lend, rstart - c.width))
            fr.draw(c, in: ctx, x: cx, y: y[2], canvasHeight: ch)
        }
    }

    /// Photo scaled to cover the canvas, heavily blurred (at 1/4 size) and darkened by 28 %.
    static func drawBlurBackground(_ ctx: CGContext, _ photo: CGImage, _ cw: Int, _ ch: Int,
                                   _ space: CGColorSpace) throws {
        let sw = max(8, cw / 4), sh = max(8, ch / 4)
        let s = max(Double(sw) / Double(photo.width), Double(sh) / Double(photo.height))
        let tw = max(sw, rnd(Double(photo.width) * s)), th = max(sh, rnd(Double(photo.height) * s))
        guard let small = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw RenderError.renderFailed
        }
        small.interpolationQuality = .medium
        small.draw(photo, in: CGRect(x: (sw - tw) / 2, y: (sh - th) / 2, width: tw, height: th))
        guard let smallImg = small.makeImage() else { throw RenderError.renderFailed }
        let sigma = Double(max(sw, sh)) * 0.045
        let blurred = CIImage(cgImage: smallImg).clampedToExtent()
            .applyingGaussianBlur(sigma: sigma)
            .cropped(to: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let blurImg = ciContext.createCGImage(blurred, from: blurred.extent, format: .RGBA8, colorSpace: space)
        else { throw RenderError.renderFailed }
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.draw(blurImg, in: CGRect(x: 0, y: 0, width: cw, height: ch))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.28))
        ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        ctx.restoreGState()
    }

    /// Soft drop shadow: a rounded-rect mask blurred with sigma m/2.5, offset down by 0.35 m.
    static func drawShadow(_ ctx: CGContext, _ rect: CGRect, radius: Int, longEdge: Int, opacity: Double) {
        let m = max(4, rnd(Double(longEdge) * 0.03))
        let mw = Int(rect.width) + 2 * m, mh = Int(rect.height) + 2 * m
        guard let gray = CGColorSpace(name: CGColorSpace.linearGray) ?? CGColorSpace(name: CGColorSpace.genericGrayGamma2_2),
              let mctx = CGContext(data: nil, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: 0, space: gray,
                                   bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        mctx.setFillColor(gray: CGFloat(opacity), alpha: 1)
        let box = CGRect(x: m, y: m, width: Int(rect.width), height: Int(rect.height))
        mctx.addPath(CGPath(roundedRect: box, cornerWidth: CGFloat(radius), cornerHeight: CGFloat(radius), transform: nil))
        mctx.fillPath()
        guard let maskImg = mctx.makeImage() else { return }
        let blurred = CIImage(cgImage: maskImg).clampedToExtent().applyingGaussianBlur(sigma: Double(m) / 2.5)
            .cropped(to: CGRect(x: 0, y: 0, width: mw, height: mh))
        guard let soft = ciContext.createCGImage(blurred, from: blurred.extent, format: .L8, colorSpace: gray) else {
            return
        }
        // soft is a grey ramp whose value is the shadow's opacity: white paints, black leaves the canvas alone.
        let dy = CGFloat(rnd(Double(m) * 0.35))
        let target = CGRect(x: rect.minX - CGFloat(m), y: rect.minY - CGFloat(m) - dy, width: CGFloat(mw),
                            height: CGFloat(mh))
        ctx.saveGState()
        ctx.clip(to: target, mask: soft)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(target)
        ctx.restoreGState()
    }

    // MARK: saving

    /// Writes a JPEG (embeds the colour profile of the image). `signature` is stored as a JPEG comment (see
    /// `OutputSignature`). Atomic: a temp file in the same folder, then a rename. With `replace: false` an existing
    /// file is never touched and `RenderError.exists` is thrown: the rename is exclusive, or on volumes that turn
    /// exclusive rename down (exFAT, some network / FUSE volumes) the file is created with O_EXCL and written in
    /// place (see `writeExclusive`).
    public static func saveJPEG(_ image: CGImage, to url: URL, quality: Double, signature: String? = nil,
                                replace: Bool = true) throws {
        try store(try encodeJPEG(image, quality: quality, signature: signature), to: url, replace: replace)
    }

    /// The JPEG bytes `saveJPEG` writes; `source` (an `OutputSignature.sourceID`) is stored next to the signature.
    public static func encodeJPEG(_ image: CGImage, quality: Double, signature: String? = nil,
                                  source: String? = nil, exif: Data? = nil) throws -> Data {
        guard max(image.width, image.height) <= 65_535 else { throw RenderError.tooLarge }     // the format's limit
        let q = Int((min(1, max(0, quality)) * 100).rounded())
        var data: Data
        let comment = signature.map { OutputSignature.comment(signature: $0, source: source) }
        if let own = JPEGEncoder.encode(image, quality: q, comment: comment, exif: exif) {
            data = own                                           // 4:4:4, profile embedded, signature in a COM segment
        } else {                                                 // (cannot happen for our canvases; ImageIO as a fallback)
            let buffer = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw RenderError.writeFailed
            }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw RenderError.writeFailed }
            data = buffer as Data
            if let exif {                                        // in place of the block ImageIO writes itself
                if let own = ExifCarry.app1(in: data), let at = data.range(of: own) { data.removeSubrange(at) }
                data.insert(contentsOf: exif, at: 2)
            }
            if let comment { data = OutputSignature.insertComment(comment, into: data) }
        }
        return data
    }

    /// Writes encoded JPEG bytes the way `saveJPEG` describes.
    public static func store(_ data: Data, to url: URL, replace: Bool) throws {
        if replace {
            let tmp = try writeTemp(data, near: url)
            let err = rename(tmp.path, url.path) == 0 ? 0 : errno
            if err != 0 { try? FileManager.default.removeItem(at: tmp) }
            try check(err)
        } else {
            _ = try storeUnique(data, base: url, first: 1, reserved: [], limit: 1)
        }
    }

    public typealias ExclusiveRename = (URL, URL) -> Int32

    /// rename with RENAME_EXCL; 0 or an errno.
    public static func renameExclusively(_ from: URL, _ to: URL) -> Int32 {
        renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
    }

    private static func writeTemp(_ data: Data, near url: URL) throws -> URL {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".ig_tmp_\(UUID().uuidString).jpg")
        do {
            try data.write(to: tmp, options: [])
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw RenderError.writeFailed
        }
        chmod(tmp.path, 0o644)
        return tmp
    }

    /// Volumes that turned exclusive rename down in this run: saves there go straight to `writeExclusive`, without
    /// first writing a temp file that could only be thrown away. Known by the volume's UUID (a device number can
    /// come back for another disk after an unplug), so an unknown volume is never assumed to be one of them.
    private static let directVolumes = DirectVolumes()

    private final class DirectVolumes: @unchecked Sendable {
        private var volumes = Set<String>()
        private let lock = NSLock()
        func contains(_ v: String) -> Bool { lock.lock(); defer { lock.unlock() }; return volumes.contains(v) }
        func insert(_ v: String) { lock.lock(); volumes.insert(v); lock.unlock() }
    }

    private static func volume(of dir: URL) -> String? {
        (try? dir.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }

    /// Writes next to `base` (an output name) under the first free name from number `first` on (1 = `base`
    /// itself, then `a_ig-2.jpg`, `-3` ... up to `limit`), skipping the names in `reserved` (lower-cased; other
    /// photos of the same export). Nothing is ever replaced: each name is tried with an exclusive rename of a temp
    /// file written once, or, on volumes that turn that down (exFAT; `renameExclusive` lets tests play one), with
    /// `writeExclusive`, after the temp file is removed so the disk never holds two copies. A name taken in the
    /// meantime just moves on to the next number. Returns where it was written.
    public static func storeUnique(_ data: Data, base: URL, first: Int = 2, reserved: Set<String>,
                                   limit: Int = 9999) throws -> URL {
        try storeUnique(data, base: base, first: first, reserved: reserved, limit: limit,
                        renameExclusive: renameExclusively, remember: true)
    }

    /// `remember`: note a volume that turns exclusive rename down (off when a test plays such a volume).
    static func storeUnique(_ data: Data, base: URL, first: Int = 2, reserved: Set<String>, limit: Int = 9999,
                            renameExclusive: ExclusiveRename, remember: Bool = false) throws -> URL {
        let dir = base.deletingLastPathComponent(), name = base.lastPathComponent
        let dev = remember ? volume(of: dir) : nil
        var tmp: URL? = nil
        if !(dev.map(directVolumes.contains) ?? false) { tmp = try writeTemp(data, near: base) }
        defer { if let tmp { try? FileManager.default.removeItem(at: tmp) } }
        let lo = max(1, first)
        guard lo <= limit else { throw RenderError.exists }
        for n in lo...limit {
            let candidate = n == 1 ? name : Files.numberedName(name, n)
            if reserved.contains(candidate.lowercased()) { continue }
            let url = dir.appendingPathComponent(candidate)
            var err: Int32
            if let t = tmp {
                err = renameExclusive(t, url)
                if err == 0 { tmp = nil; return url }            // the temp file is the output now
                if lacksExclusiveRename(err) {
                    try? FileManager.default.removeItem(at: t)
                    tmp = nil
                    if let dev { directVolumes.insert(dev) }
                    err = writeExclusive(data, to: url)
                }
            } else {
                err = writeExclusive(data, to: url)
            }
            if err == 0 { return url }
            if err != EEXIST { throw RenderError.writeFailed }
        }
        throw RenderError.exists
    }

    private static func check(_ err: Int32) throws {
        if err != 0 { throw err == EEXIST ? RenderError.exists : RenderError.writeFailed }
    }

    /// errno values with which a volume turns down RENAME_EXCL itself (as opposed to "the name exists").
    static func lacksExclusiveRename(_ err: Int32) -> Bool {
        [ENOTSUP, EOPNOTSUPP, EINVAL, ENOSYS].contains(err)
    }

    /// For volumes without exclusive rename: creates `url` with O_EXCL, which is atomic there too (EEXIST when the
    /// name is taken, so nothing is ever replaced), and writes the JPEG into it. Unlike the temp-file path, another
    /// program may see the file while it is being written. When writing fails, the file this call created is
    /// removed (checked by inode and size first; exFAT makes inode numbers up, so a same-named file another app
    /// saves in that instant is not told apart for sure). A crash in the middle can leave a cut-off file: it has no
    /// JPEG end marker, so `OutputSignature.existing` does not take it for a finished export and the overwrite
    /// prompt counts it as different; it is never removed on a guess. Like the temp-file path, no fsync. Network / FUSE file systems that only emulate O_EXCL give no such
    /// guarantee. Returns 0 or an errno. (Foundation's `.withoutOverwriting` also uses O_EXCL, but leaves a partial
    /// file behind when the disk fills up.)
    static func writeExclusive(_ data: Data, to url: URL) -> Int32 {
        var fd: Int32
        repeat { fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644) } while fd < 0 && errno == EINTR
        guard fd >= 0 else { return errno }
        fchmod(fd, 0o644)                                        // as the temp-file path, whatever the umask
        var err: Int32 = 0
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            var done = 0
            while done < buf.count {
                let n = write(fd, buf.baseAddress! + done, buf.count - done)
                if n > 0 { done += n; continue }
                if n < 0 && errno == EINTR { continue }
                err = n < 0 ? errno : EIO                        // 0 bytes written: no progress, do not spin
                return
            }
        }
        // Identity of the file this call created, taken after writing: exFAT makes inode numbers up from where the
        // data lies, so they change once the empty file gets its first cluster. (fstat on an open file only fails
        // when the volume is gone, and then nothing could be removed anyway.)
        var mine = stat()
        let known = fstat(fd, &mine) == 0
        if close(fd) != 0, errno != EINTR, err == 0 { err = errno }   // EINTR: on macOS the fd is closed anyway
        if err != 0 {
            var now = stat()
            if known, lstat(url.path, &now) == 0, (now.st_mode & S_IFMT) == S_IFREG,
               now.st_dev == mine.st_dev, now.st_ino == mine.st_ino, now.st_size <= mine.st_size {
                unlink(url.path)                                 // the file this call created
            }
        }
        return err
    }
}
