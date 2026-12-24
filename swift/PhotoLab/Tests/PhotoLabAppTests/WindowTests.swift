import AppKit
import XCTest
@testable import PhotoLabApp

@MainActor final class WindowTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("photolab-window-\(UUID().uuidString)")
    private var opened = 0

    override func setUp() async throws {
        _ = NSApplication.shared
        for (key, name) in [("PHOTOLAB_STATE_DIR", "state"), ("PHOTOLAB_CACHE_DIR", "cache")] {      // never the user's own
            let dir = base.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            setenv(key, dir.path, 1)
        }
        AppDelegate.openMain = { [unowned self] in opened += 1 }
    }

    override func tearDown() async throws {
        AppDelegate.openMain = nil
        NSApp.appearance = nil
        try FileManager.default.removeItem(at: base)
    }

    func testADockClickOpensTheMainWindowOnlyWhenItIsClosed() {
        let delegate = AppDelegate()
        XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
        XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true), "only the style editor is open")
        XCTAssertEqual(opened, 2)
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 50, height: 50), styleMask: .titled,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("main")
        window.orderFront(nil)
        XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true))
        XCTAssertEqual(opened, 2)
        window.close()
    }

    func testAnExportThatEndsWithTheWindowClosedBringsItBackWithItsMessage() async throws {
        let photos = base.appendingPathComponent("in"), out = base.appendingPathComponent("out")
        for dir in [photos, out] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try Data("not a photo".utf8).write(to: photos.appendingPathComponent("a.jpg"))
        let model = AppModel()
        model.outputDir = out
        model.add(urls: [photos])
        try await wait { !model.photos.isEmpty }
        model.export()
        try await wait { !model.busy }
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(model.status.contains("失敗 1 張"), model.status)
    }

    func testTheAppearanceIsSetForTheWholeApp() {
        let model = AppModel()
        model.applyAppearance()
        XCTAssertEqual(NSApp.appearance?.name, .aqua)            // light by default, whatever the system uses
        model.appearance = "dark"
        XCTAssertEqual(NSApp.appearance?.name, .darkAqua)
        model.appearance = "system"
        XCTAssertNil(NSApp.appearance)
    }

    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<1000 where !done() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(done(), "timed out")
    }
}
