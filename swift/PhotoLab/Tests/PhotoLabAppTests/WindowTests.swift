import AppKit
import XCTest
@testable import PhotoLabApp

@MainActor final class WindowTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("photolab-window-\(UUID().uuidString)")
    /// One for all the tests: `ThumbCache` reads its folder once per process.
    private static let cache = FileManager.default.temporaryDirectory.appendingPathComponent("photolab-window-cache-\(UUID().uuidString)")
    private var opened = 0

    override class func tearDown() {
        try? FileManager.default.removeItem(at: cache)
        super.tearDown()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        for (key, dir) in [("PHOTOLAB_STATE_DIR", base.appendingPathComponent("state")), ("PHOTOLAB_CACHE_DIR", Self.cache)] {      // never the user's own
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
        window.identifier = NSUserInterfaceItemIdentifier(AppDelegate.mainID)
        window.orderFront(nil)
        XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true))
        XCTAssertEqual(opened, 2)
        window.identifier = nil                                  // so that no later test finds it
        window.close()
    }

    func testAHiddenAppIsLeftAloneUntilTheUserBringsItBack() {
        let delegate = AppDelegate(), unhidden = Notification(name: NSApplication.didUnhideNotification)
        delegate.applicationDidUnhide(unhidden)
        XCTAssertEqual(opened, 0, "nothing was waiting")
        AppDelegate.showIfClosed(hidden: true)
        XCTAssertEqual(opened, 0)
        delegate.applicationDidUnhide(unhidden)
        XCTAssertEqual(opened, 1)
        delegate.applicationDidUnhide(unhidden)
        XCTAssertEqual(opened, 1, "only once")
    }

    func testAMinimisedWindowIsNotClosed() {
        final class Minimised: NSWindow { override var isMiniaturized: Bool { true } }
        let window = Minimised(contentRect: CGRect(x: -5000, y: -5000, width: 50, height: 50), styleMask: .titled,
                               backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier(AppDelegate.mainID)
        window.orderFront(nil)
        window.orderOut(nil)
        XCTAssertTrue(NSApp.windows.contains(window))
        AppDelegate.showIfClosed(hidden: false)
        XCTAssertEqual(opened, 0)
        window.identifier = nil                                  // so that no later test finds it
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

    func testAnExportThatAsksAboutEarlierFilesBringsTheWindowBack() async throws {
        let photos = base.appendingPathComponent("in"), out = base.appendingPathComponent("out")
        for dir in [photos, out] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        let image = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 3,
                                                   hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(image.representation(using: .jpeg, properties: [:])).write(to: photos.appendingPathComponent("a.jpg"))
        let model = AppModel()
        model.outputDir = out
        model.add(urls: [photos])
        try await wait { !model.photos.isEmpty }
        model.export()
        try await wait { !model.busy }
        XCTAssertTrue(model.status.contains("完成 1 張"), model.status)
        opened = 0
        model.export()
        try await wait { !model.planning && !model.exporting }
        XCTAssertNotNil(model.overwritePrompt)
        XCTAssertEqual(opened, 1)
    }

    func testAnExportThatIsRefusedBringsTheWindowBackWithTheReason() async throws {
        try Data("not a photo".utf8).write(to: base.appendingPathComponent("a.jpg"))
        let model = AppModel()
        model.outputDir = base
        model.add(urls: [base])
        try await wait { !model.photos.isEmpty }
        model.export()
        XCTAssertTrue(model.status.contains("輸出資料夾不能和來源資料夾相同"), model.status)
        XCTAssertEqual(opened, 1)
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
