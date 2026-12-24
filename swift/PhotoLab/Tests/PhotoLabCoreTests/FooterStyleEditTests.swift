import XCTest
@testable import PhotoLabCore

final class FooterStyleEditTests: XCTestCase {
    private func style() -> FooterStyle {
        var s = FooterStyle.default
        s.setBlock("left", StyleBlock(align: "left", lines: [StyleLine(items: ["logo", "model_auto", "lens"]),
                                                              StyleLine(items: ["date"])]))
        s.setBlock("center", StyleBlock(align: "center", lines: []))
        s.setBlock("right", StyleBlock(align: "right", lines: [StyleLine(items: ["exposure"])]))
        return s
    }
    private func items(_ s: FooterStyle, _ b: String, _ l: Int) -> [String] { s.block(b).lines[l].items }

    func testMoveRightWithinLine() {            // the reported case: model -> after lens
        var s = style()
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 1, toBlock: "left", line: 0, before: nil))
        XCTAssertEqual(items(s, "left", 0), ["logo", "lens", "model_auto"])
    }
    func testMoveBeforeNextButOne() {
        var s = style()
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 0, toBlock: "left", line: 0, before: 2))
        XCTAssertEqual(items(s, "left", 0), ["model_auto", "logo", "lens"])
    }
    func testMoveLeft() {
        var s = style()
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 2, toBlock: "left", line: 0, before: 0))
        XCTAssertEqual(items(s, "left", 0), ["lens", "logo", "model_auto"])
    }
    func testDropOnItselfOrNeighbourSlotKeepsOrder() {
        var s = style()
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 1, toBlock: "left", line: 0, before: 1))
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 1, toBlock: "left", line: 0, before: 2))
        XCTAssertEqual(items(s, "left", 0), ["logo", "model_auto", "lens"])
    }
    func testMoveLastToEndKeepsOrder() {
        var s = style()
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 2, toBlock: "left", line: 0, before: nil))
        XCTAssertEqual(items(s, "left", 0), ["logo", "model_auto", "lens"])
    }
    func testMoveAcrossLinesAndBlocks() {
        var s = style()
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 0, index: 2, toBlock: "left", line: 1, before: 0))
        XCTAssertEqual(items(s, "left", 0), ["logo", "model_auto"])
        XCTAssertEqual(items(s, "left", 1), ["lens", "date"])
        XCTAssertTrue(s.moveItem(fromBlock: "left", line: 1, index: 1, toBlock: "right", line: 0, before: nil))
        XCTAssertEqual(items(s, "right", 0), ["exposure", "date"])
    }
    func testFullLineRejectsForeignItem() {
        var s = style()
        s.setBlock("right", StyleBlock(align: "right", lines: [StyleLine(items: Array(repeating: "lens",
                                                                                     count: FooterStyle.maxItems))]))
        XCTAssertFalse(s.moveItem(fromBlock: "left", line: 0, index: 0, toBlock: "right", line: 0, before: nil))
        XCTAssertEqual(items(s, "left", 0).count, 3)
        XCTAssertFalse(s.insertItem("date", block: "right", line: 0, before: nil))
    }
    func testInsertAndRemove() {
        var s = style()
        XCTAssertTrue(s.insertItem("custom", block: "left", line: 1, before: 0))
        XCTAssertEqual(items(s, "left", 1), ["custom", "date"])
        XCTAssertTrue(s.removeItem(block: "left", line: 1, index: 0))
        XCTAssertEqual(items(s, "left", 1), ["date"])
    }
    func testInvalidInputIsRejected() {
        var s = style()
        let before = s
        XCTAssertFalse(s.insertItem("../etc", block: "left", line: 0, before: nil))
        XCTAssertFalse(s.insertItem("date", block: "top", line: 0, before: nil))
        XCTAssertFalse(s.insertItem("date", block: "left", line: 9, before: nil))
        XCTAssertFalse(s.removeItem(block: "left", line: 0, index: 9))
        XCTAssertFalse(s.moveItem(fromBlock: "left", line: 0, index: -1, toBlock: "left", line: 0, before: 0))
        XCTAssertEqual(s, before)
    }
    func testSwapBlocksKeepsAlignmentOfPosition() {
        var s = style()
        XCTAssertTrue(s.swapBlocks("left", "right"))
        XCTAssertEqual(items(s, "right", 0), ["logo", "model_auto", "lens"])
        XCTAssertEqual(items(s, "left", 0), ["exposure"])
        XCTAssertEqual(s.block("left").align, "left")
        XCTAssertEqual(s.block("right").align, "right")
        XCTAssertFalse(s.swapBlocks("left", "left"))
    }

    // click to show or hide, line order and size

    func testToggleShowsThenHidesAnElement() {
        var s = style()
        let before = s
        XCTAssertTrue(s.toggleItem("custom", block: "left", line: 1))
        XCTAssertEqual(items(s, "left", 1), ["date", "custom"])
        XCTAssertTrue(s.toggleItem("custom", block: "left", line: 1))
        XCTAssertEqual(s, before)
    }
    func testToggleInALineThatDoesNotExistYet() {
        var s = style()
        XCTAssertTrue(s.toggleItem("lens", block: "center", line: 1))
        XCTAssertEqual(s.center.lines.map(\.items), [[], ["lens"]])
        XCTAssertEqual(s.center.lines[1].color, "weak")
        XCTAssertEqual(FooterStyle.sanitize(s.json).center.lines.map(\.items), [["lens"]])   // empty lines are not kept
    }
    func testEmptyLinesNeverReachTheSavedForm() {       // the export fingerprint is made from it
        let before = style()
        var s = before
        XCTAssertTrue(s.toggleItem("lens", block: "center", line: 1))
        XCTAssertTrue(s.toggleItem("lens", block: "center", line: 1))
        XCTAssertNotEqual(s, before)
        XCTAssertEqual(s.json as NSDictionary, before.json as NSDictionary)
    }
    func testToggleTakesOutDuplicates() {
        var s = style()
        s.left.lines[1].items = ["date", "lens", "date"]
        XCTAssertTrue(s.toggleItem("date", block: "left", line: 1))
        XCTAssertEqual(items(s, "left", 1), ["lens"])
    }
    func testToggleRefusesWhatDoesNotFit() {
        var s = style()
        s.right.lines[0].items = Array(repeating: "iso", count: FooterStyle.maxItems)
        let before = s
        XCTAssertFalse(s.toggleItem("date", block: "right", line: 0))
        XCTAssertFalse(s.toggleItem("gps", block: "center", line: 0))
        XCTAssertFalse(s.toggleItem("date", block: "top", line: 0))
        XCTAssertFalse(s.toggleItem("date", block: "left", line: FooterStyle.maxLines))
        XCTAssertEqual(s, before)
    }
    func testSwapLinesKeepsEachLinesLook() {
        var s = style()
        s.left.lines[1].size = 80
        XCTAssertTrue(s.swapLines("left"))
        XCTAssertEqual(items(s, "left", 0), ["date"])
        XCTAssertEqual(s.left.lines.map(\.size), [80, 100])
        XCTAssertFalse(s.swapLines("right"))
        XCTAssertFalse(s.swapLines("center"))
    }
    func testLineSizeStaysInRange() {
        var s = style()
        XCTAssertTrue(s.resizeLine("left", line: 0, by: -5))
        XCTAssertEqual(s.left.lines[0].size, 95)
        s.left.lines[0].size = 198
        XCTAssertTrue(s.resizeLine("left", line: 0, by: 5))
        XCTAssertEqual(s.left.lines[0].size, 200)
        XCTAssertFalse(s.resizeLine("left", line: 0, by: 5))
        XCTAssertFalse(s.resizeLine("left", line: 7, by: 5))
        XCTAssertEqual(FooterStyle.sanitize(s.json).left.lines[0].size, 200)
    }

    func testNumbersZeroAndOneFromJSONAreNotBooleans() throws {
        let o = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(#"{"zero": 0, "one": 1, "half": 0.5, "yes": true, "text": "1"}"#.utf8)) as? [String: Any])
        XCTAssertEqual(Clamp.number(o["zero"]), 0)
        XCTAssertEqual(Clamp.value(o["zero"], 0, 50, 10), 0)
        XCTAssertEqual(Clamp.value(o["one"], 0, 50, 10), 1)
        XCTAssertEqual(Clamp.value(o["half"], 0, 50, 10), 0.5)
        XCTAssertEqual(Clamp.value(o["text"], 0, 50, 10), 1)
        XCTAssertNil(Clamp.number(o["yes"]))
        XCTAssertEqual(Clamp.value(o["yes"], 0, 50, 10), 10)
    }
}
