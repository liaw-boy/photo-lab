import CoreGraphics
import XCTest
@testable import PhotoLabCore

final class FooterBaselineTests: XCTestCase {
    private let renderer: FooterRenderer = {
        let none = URL(fileURLWithPath: "/nonexistent")
        return FooterRenderer(spec: FooterSpec(), resources: Resources(logosDir: none, fontsDir: none),
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, onDark: false)
    }()

    /// The last row (from the top) with ink between two columns.
    private func inkBottom(_ p: Piece, _ columns: Range<Int>) throws -> Int {
        let c = try XCTUnwrap(renderer.context(p.width, p.height))
        c.draw(p.image, in: CGRect(x: 0, y: 0, width: p.width, height: p.height))
        let px = try XCTUnwrap(c.data).assumingMemoryBound(to: UInt8.self)
        return try XCTUnwrap((0..<p.height).last { y in columns.contains { px[y * c.bytesPerRow + $0 * 4 + 3] > 127 } })
    }

    func testTextWithADescenderSharesTheBaseline() throws {
        let plain = try XCTUnwrap(renderer.text("H", size: 60, color: (0, 0, 0)))
        let place = try XCTUnwrap(renderer.text("Tp", size: 60, color: (0, 0, 0)))
        XCTAssertGreaterThan(place.descent, 5)
        for plainFirst in [true, false] {
            let row = try XCTUnwrap(renderer.row(plainFirst ? [plain, place] : [place, plain], gap: 20, divider: false))
            let h = plainFirst ? 0 : place.width + 20, t = plainFirst ? plain.width + 20 : 0
            let hBottom = try inkBottom(row, h..<(h + plain.width))
            let tBottom = try inkBottom(row, t..<(t + 25))           // the "T" only
            XCTAssertLessThanOrEqual(abs(hBottom - tBottom), 1)
            XCTAssertEqual(row.descent, place.descent)               // a row inside a row keeps its baseline
        }
    }

    /// The first rows are level too when only one block has something taller than digits in its second row.
    func testFirstRowsShareABaselineToo() throws {
        func text(_ s: String) -> Piece? { renderer.text(s, size: 60, color: (0, 0, 0)) }
        let first = try XCTUnwrap(text("H"))
        let withLogo = renderer.row([renderer.spacer(80, 120), text("H")], gap: 5, divider: false)
        for tall in [text("範例"), withLogo] {
            let blocks = [[first, text("H")], [first, tall]]
            let second = renderer.secondRow(blocks)
            let pieces = blocks.map { renderer.stack($0, gap: 30, align: "left", second: second) }
            let y = Renderer.tops(pieces, mid: 500)
            // the first row is the top of each piece, so equal tops mean equal first baselines
            XCTAssertEqual(y[0], y[1])
            XCTAssertEqual(y[0] + pieces[0]!.height - pieces[0]!.descent, y[1] + pieces[1]!.height - pieces[1]!.descent)
        }
        XCTAssertEqual(renderer.secondRow([[first, nil], [nil, first]]), 0)      // one-line blocks do not count
    }

    func testTextWithoutInkOrBelowTheBaselineDoesNotCrash() {
        for s in [" ", "\u{2800}", "\u{200B}", "_", "'"] {
            let p = renderer.text(s, size: 60, color: (0, 0, 0))
            let stack = renderer.stack([renderer.row([p, p], gap: 5, divider: true), p], gap: 10, align: "left")
            XCTAssertEqual(stack == nil, p == nil)
        }
    }

    func testRowWithoutDescendersKeepsItsHeight() throws {
        let text = try XCTUnwrap(renderer.text("H", size: 60, color: (0, 0, 0)))
        let logo = try XCTUnwrap(renderer.spacer(30, 90))
        XCTAssertEqual(try XCTUnwrap(renderer.row([logo, text], gap: 5, divider: false)).height, 90)
    }

    func testBlocksWithTheSameNumberOfLinesShareABaseline() throws {
        func text(_ s: String) -> Piece? { renderer.text(s, size: 60, color: (0, 0, 0)) }
        let logo = renderer.spacer(90, 80)
        let left = try XCTUnwrap(renderer.stack([renderer.row([logo, text("H")], gap: 5, divider: false), text("H")],
                                                gap: 30, align: "left"))
        let right = try XCTUnwrap(renderer.stack([text("H"), text("Tp")], gap: 30, align: "right"))
        let y = Renderer.tops([left, right, logo], mid: 500)
        XCTAssertEqual(y[0] + left.height - left.descent, y[1] + right.height - right.descent)
        XCTAssertEqual(y[2], 460)                                    // a logo alone stays centred
        let hanging = try XCTUnwrap(renderer.stack([text("Tp"), text("H")], gap: 30, align: "left"))
        let plain = try XCTUnwrap(renderer.stack([text("H"), text("H")], gap: 30, align: "left"))
        XCTAssertEqual(hanging.height, plain.height, accuracy: 2)    // a "p" above does not widen the line spacing
        let small = try XCTUnwrap(renderer.resized(right, right.width / 2, right.height / 2))
        XCTAssertEqual(small.lines, 2)
        XCTAssertEqual(small.descent, right.descent / 2, accuracy: 1)
        XCTAssertEqual(Renderer.tops([right], mid: 500)[0], Renderer.rnd(500 - Double(right.height) / 2))
    }
}
