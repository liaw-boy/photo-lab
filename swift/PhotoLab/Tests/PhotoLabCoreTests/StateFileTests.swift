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

    func testPartsThatASaveWouldLose() {
        func loses(_ json: String, kept: Int = 0, folders: Int = 0, imported: Int = 0) throws -> Bool {
            let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            return StateFile.losesParts(o, keptPresets: kept, folders: folders, imported: imported)
        }
        XCTAssertFalse(try loses(#"{"settings": {}, "presets": {"A": {}}, "sources": []}"#, kept: 1))
        XCTAssertFalse(try loses(#"{"view": "all"}"#, kept: 0), "older files may lack both")
        XCTAssertTrue(try loses(#"{"settings": [1], "presets": {}}"#, kept: 0))
        XCTAssertTrue(try loses(#"{"settings": {}, "presets": ["A"]}"#, kept: 0))
        XCTAssertTrue(try loses(#"{"presets": {"A": {}, "B": "x"}}"#, kept: 1), "one unusable, or beyond the limit")
        XCTAssertFalse(try loses(#"{"folders": ["/a", "/b"], "imported": ["/c.jpg"]}"#, folders: 2, imported: 1))
        XCTAssertFalse(try loses(#"{"sources": ["/a"]}"#, folders: 1), "the older name of folders")
        for bad in [#"{"folders": "/a"}"#, #"{"folders": {"a": 1}}"#, #"{"sources": 1}"#, #"{"imported": "/c.jpg"}"#] {
            XCTAssertTrue(try loses(bad), bad)
        }
        XCTAssertTrue(try loses(#"{"folders": ["/a", "/b"]}"#, folders: 1), "beyond the limit")
        XCTAssertTrue(try loses(#"{"imported": ["/c.jpg", 5]}"#, imported: 1), "one unusable")
    }

    func testCopyAsideKeepsTheFileAndCopiesItOnce() throws {
        let first = dir.appendingPathComponent("settings-damaged.json")
        try Data("older".utf8).write(to: first)
        try Data("now".utf8).write(to: file)
        for _ in 0..<2 {                                        // the second start finds the copy of the first
            XCTAssertEqual(StateFile.copyAside(file)?.lastPathComponent, "settings-damaged-2.json")
        }
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "older")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "now")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 3)
        try FileManager.default.removeItem(at: file)
        XCTAssertNil(StateFile.copyAside(file))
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
