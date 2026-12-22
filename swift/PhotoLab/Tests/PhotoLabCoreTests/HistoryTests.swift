import XCTest
@testable import PhotoLabCore

final class HistoryTests: XCTestCase {
    func testUndoRedoAndNewChangeDropsRedo() {
        var h = History<Int>()
        h.record(0, key: nil, at: 0)
        h.record(1, key: nil, at: 5)
        XCTAssertEqual(h.undo { _ in 2 }, 1)
        XCTAssertEqual(h.undo { _ in 1 }, 0)
        XCTAssertNil(h.undo { _ in 0 })
        XCTAssertEqual(h.redo { _ in 0 }, 1)
        XCTAssertTrue(h.canRedo)
        h.record(1, key: nil, at: 5.01)            // right after an undo: still a step of its own
        XCTAssertFalse(h.canRedo)
        XCTAssertEqual(h.undo { _ in 9 }, 1)
    }

    func testADragIsOneStepButTheNextActionIsNot() {
        var h = History<Int>()
        for i in 0..<10 { h.record(i, key: "amount", at: Double(i) * 0.2) }
        h.record(10, key: nil, at: 2.0)            // another control soon after the drag
        XCTAssertEqual(h.undo { _ in 11 }, 10)
        XCTAssertEqual(h.undo { _ in 10 }, 0)
        XCTAssertFalse(h.canUndo)
    }

    func testAHeldDragIsOneStepAndTheNextDragAnother() {
        var h = History<Int>()
        h.record(0, key: "drag 1", window: .infinity, at: 0)
        h.record(1, key: "drag 1", window: .infinity, at: 30)      // held still to look at the preview
        h.record(2, key: "drag 2", window: .infinity, at: 30.3)
        XCTAssertEqual(h.undo { _ in 3 }, 2)
        XCTAssertEqual(h.undo { _ in 2 }, 0)
        XCTAssertFalse(h.canUndo)
    }

    func testDiscreteChangesStaySeparateUnlessOneAction() {
        var h = History<Int>()
        h.record(0, key: nil, at: 0)
        h.record(1, key: nil, at: 0.01)            // second write of the same click
        h.record(2, key: nil, at: 0.4)
        XCTAssertEqual(h.undo { _ in 3 }, 2)
        XCTAssertEqual(h.undo { _ in 2 }, 0)
    }

    func testLimitDropsTheOldest() {
        var h = History<Int>(limit: 2)
        for i in 0..<4 { h.record(i, key: nil, at: Double(i)) }
        XCTAssertEqual(h.undo { _ in 4 }, 3)
        XCTAssertEqual(h.undo { _ in 3 }, 2)
        XCTAssertFalse(h.canUndo)
    }
}
