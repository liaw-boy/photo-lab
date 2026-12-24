import XCTest
@testable import PhotoLabCore

final class PhotoMemoryTests: XCTestCase {
    private let a = URL(fileURLWithPath: "/a/IMG_0001.jpg"), b = URL(fileURLWithPath: "/a/IMG_0002.jpg")
    private let c = URL(fileURLWithPath: "/b/IMG_0003.jpg")

    func testTicksAndMarksOutliveAnotherSource() {
        var m = PhotoMemory()
        XCTAssertTrue(m.ticked(a))                                  // a new photo: ticked, no mark
        XCTAssertEqual(m.mark(a), .none)
        m.setTicks([a: true, b: false])
        m.setMark(.failed, for: a)
        m.setMark(.done, for: b)
        m.setTicks([c: false])                                      // now folder b is listed ...
        m.startExport(of: [c])                                      // ... and exported
        m.setMark(.done, for: c)
        XCTAssertEqual([a, b, c].map(m.ticked), [true, false, false])
        XCTAssertEqual([a, b, c].map(m.mark), [.failed, .done, .done])
    }

    func testANewExportClearsOnlyItsOwnPhotos() {
        var m = PhotoMemory()
        for u in [a, b, c] { m.setMark(.failed, for: u) }
        m.startExport(of: [a, c])
        XCTAssertEqual([a, b, c].map(m.mark), [.none, .failed, .none])
        m.setTicks([a: false])
        m.clearMarks()                                              // another output folder: the ticks stay
        XCTAssertEqual(m.mark(b), .none)
        XCTAssertFalse(m.ticked(a))
    }

    func testUndoBringsTheTicksBackAndKeepsTheMarks() {
        var m = PhotoMemory(ticks: [a: false])
        let before = m.ticks
        m.setTicks([a: true, b: false])
        m.setMark(.skipped, for: a)
        m.restoreTicks(before)
        XCTAssertEqual([a, b].map(m.ticked), [false, true])
        XCTAssertEqual(m.mark(a), .skipped)
    }

    func testRestoredSourcesKeepWhatWasAddedSince() {
        XCTAssertEqual(Files.restored([a, b], current: [b, c], limit: 10), [a, b, c])
        XCTAssertEqual(Files.restored([a, b], current: [], limit: 10), [a, b])
        XCTAssertEqual(Files.restored([a, b], current: [b, c], limit: 2), [b, c])      // full: the added one stays
        XCTAssertEqual(Files.restored([a, b], current: [c], limit: 2), [a, c])
    }

    func testQuittingAsksWhileAnExportIsUnderWay() {
        XCTAssertEqual(ExportStage.allCases.filter(\.unfinished), [.planning, .asking, .exporting])
    }
}
