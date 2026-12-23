import XCTest
@testable import PhotoLabCore

final class StateFileTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("settings.json") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("photolab-state-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func kind() -> String {
        switch StateFile.read(file, maxBytes: 100) {
        case .missing: return "missing"
        case .object: return "object"
        case .unusable: return "unusable"
        }
    }

    func testADamagedFileIsNotTakenForAFirstStart() throws {
        XCTAssertEqual(kind(), "missing")
        try Data(#"{"view": "all"}"#.utf8).write(to: file)
        XCTAssertEqual(kind(), "object")
        for bad in ["", #"{"presets": {"My lo"#, "[1, 2]", "{\"a\": \"" + String(repeating: "x", count: 200) + "\"}"] {
            try Data(bad.utf8).write(to: file)
            XCTAssertEqual(kind(), "unusable", bad)
        }
    }

    func testSetAsideKeepsEveryDamagedFile() throws {
        for (text, name) in [("first", "settings-damaged.json"), ("second", "settings-damaged-2.json")] {
            try Data(text.utf8).write(to: file)
            XCTAssertEqual(StateFile.setAside(file)?.lastPathComponent, name)
            XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8), text)
            XCTAssertEqual(kind(), "missing")
        }
        XCTAssertNil(StateFile.setAside(file))
    }
}
