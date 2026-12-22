import XCTest
@testable import PhotoLabCore

final class LUTPackTests: XCTestCase {
    func testNamesAndVariants() {
        XCTAssertEqual(LUTPack.displayName("kodak_tri-x_400"), "Kodak Tri-X 400")
        XCTAssertEqual(LUTPack.displayName("fuji_fp-100c"), "Fuji FP-100C")
        XCTAssertEqual(LUTPack.displayName("ilford_hp_5_plus_400"), "Ilford HP 5 Plus 400")
        XCTAssertEqual(LUTPack.displayName("fuji_xtrans_iii_classic_chrome"), "Classic Chrome")
        XCTAssertEqual(LUTPack.split("kodak_portra_400_cold_++").base, "kodak_portra_400")
        XCTAssertEqual(LUTPack.split("kodak_portra_400_cold_++").variant, "冷 ++")
        XCTAssertEqual(LUTPack.split("kodak_portra_400").variant, "標準")
        XCTAssertEqual(LUTPack.split("polaroid_px-680_-").variant, "−")
    }

    func testFilmsGroupVariantsDarkToBright() {
        let all = Set(LUTPack.files.map { LUTPack.name(of: $0.path) })
        let neg = LUTPack.films(in: LUTPack.categories[0], installed: all)
        let portra = neg.first { $0.title == "Kodak Portra 400" }
        XCTAssertEqual(portra?.variants.map(\.label), ["−", "標準", "+", "++"])
        XCTAssertEqual(portra?.variants.count, 4)
        XCTAssertTrue(neg.contains { $0.title.hasSuffix("（舊版）") })
        XCTAssertLessThan(LUTPack.categories.reduce(0) { $0 + LUTPack.films(in: $1, installed: all).count }, 120)
        XCTAssertTrue(LUTPack.films(in: LUTPack.categories[0], installed: []).isEmpty)
        XCTAssertEqual(LUTPack.files.count, 284)
    }

    func testPackNamesResolveOnlyInsideKnownFolders() {
        let dir = URL(fileURLWithPath: "/tmp/luts")
        XCTAssertEqual(LUTLibrary.url(for: "film/bw/kodak_tri-x_400.cube", in: dir)?.path,
                       "/tmp/luts/film/bw/kodak_tri-x_400.cube")
        XCTAssertNil(LUTLibrary.url(for: "film/../x.cube", in: dir))
        XCTAssertNil(LUTLibrary.url(for: "film/bw/../x.cube", in: dir))
        XCTAssertNil(LUTLibrary.url(for: "film/print/x.cube", in: dir))
        XCTAssertNil(LUTLibrary.url(for: "other/bw/x.cube", in: dir))
        XCTAssertNil(LUTLibrary.url(for: "film/bw/.hidden.cube", in: dir))
    }

    func testVerifyNeedsExactBytesAndAValidTable() throws {
        let cube = Data("LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".utf8)
        let hash = "b0f6b6ea0e31b2c8b4fd06c0b4cd4e1d3f5d9c3a9c5f2c3a4b5c6d7e8f9a0b1c"
        XCTAssertFalse(LUTPack.verify(cube, sha256: hash))
        let real = SHA256Hex(cube)
        XCTAssertTrue(LUTPack.verify(cube, sha256: real))
        XCTAssertFalse(LUTPack.verify(Data("junk".utf8), sha256: SHA256Hex(Data("junk".utf8))))
        XCTAssertEqual(LUTPack.remoteURL("bw/a.cube").absoluteString,
                       "https://raw.githubusercontent.com/YahiaAngelo/Film-Luts/\(LUTPack.commit)/luts/bw/a.cube")
    }

    /// Every downloaded file parses (set PHOTOLAB_LUTPACK_DIR to a folder holding the pack's luts/ tree).
    func testDownloadedPackMatchesManifest() throws {
        guard let d = ProcessInfo.processInfo.environment["PHOTOLAB_LUTPACK_DIR"] else { throw XCTSkip("no pack dir") }
        for f in LUTPack.files {
            let data = try Data(contentsOf: URL(fileURLWithPath: d).appendingPathComponent(f.path))
            XCTAssertTrue(LUTPack.verify(data, sha256: f.sha256), f.path)
        }
    }

    func testBrandsCoverEveryFileOnceAndSayTypeOnClash() {
        let all = Set(LUTPack.files.map { LUTPack.name(of: $0.path) })
        let films = LUTPack.brands.flatMap { LUTPack.films(in: $0, installed: all) }
        XCTAssertEqual(films.flatMap(\.variants).count, LUTPack.files.count)
        let kodak = LUTPack.films(in: LUTPack.brands[0], installed: all).map(\.title)
        XCTAssertTrue(kodak.contains("Kodak Tri-X 400（黑白）") && kodak.contains("Kodak Tri-X 400（負片）"), "\(kodak)")
        XCTAssertEqual(Set(kodak).count, kodak.count)
    }

    func testSubgroupsSplitByTheOtherAxisWithoutLosingFiles() {
        let all = Set(LUTPack.files.map { LUTPack.name(of: $0.path) })
        for c in LUTPack.categories + LUTPack.brands {
            let whole = LUTPack.films(in: c, installed: all).flatMap(\.variants).count
            let subs = LUTPack.subgroups(of: c, installed: all)
            XCTAssertEqual(subs.flatMap { LUTPack.films(in: $0, installed: all) }.flatMap(\.variants).count, whole, c.id)
        }
        XCTAssertEqual(LUTPack.subgroups(of: LUTPack.brands[0], installed: all).map(\.title), ["負片", "正片", "黑白"])
    }

    func testCoverPrefersColour() {
        let all = Set(LUTPack.files.map { LUTPack.name(of: $0.path) })
        func cover(_ title: String) -> String? {
            LUTPack.brands.first { $0.title == title }.flatMap { LUTPack.cover(of: $0, installed: all) }?.id
        }
        XCTAssertEqual(cover("Fujifilm"), "fujixtransiii/fuji_xtrans_iii_astia")
        XCTAssertEqual(cover("Polaroid"), "colorslide/polaroid_669")
        XCTAssertTrue(cover("Ilford")?.contains("ilford") ?? false)     // all black and white: still has a preview
    }

    func testMissingIsWhatIsNotInstalled() {
        let names = LUTPack.files.map { LUTPack.name(of: $0.path) }
        XCTAssertEqual(LUTPack.missing(installed: []).count, names.count)
        XCTAssertEqual(LUTPack.missing(installed: Set(names.dropFirst(2))).map(\.path), LUTPack.files.prefix(2).map(\.path))
        XCTAssertTrue(LUTPack.missing(installed: Set(names)).isEmpty)
    }
}

import CryptoKit
private func SHA256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
