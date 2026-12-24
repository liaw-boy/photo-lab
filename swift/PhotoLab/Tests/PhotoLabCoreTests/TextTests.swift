import XCTest
@testable import PhotoLabCore

final class TextTests: XCTestCase {
    func testStackedMarksAreCutAndOrdinaryTextIsNot() {
        let marks = String(repeating: "\u{301}", count: 5000)
        XCTAssertEqual(Text.clean("Le" + marks + "ns").unicodeScalars.count, 19)       // L, e + 15 marks, n, s
        XCTAssertLessThanOrEqual(Text.clean(String(repeating: "e" + marks, count: 60)).unicodeScalars.count, 48 * 16)
        for s in ["Café 50mm F1.8", "Cafe\u{301}", "Tie\u{302}\u{301}ng Vie\u{323}\u{302}t", "臺北 夜景", "が か\u{3099}",
                  "한국어 \u{1112}\u{1161}\u{11AB}", "कार्त्स्न्य", "👍🏽 🇹🇼 1️⃣ ❤️"] {
            XCTAssertEqual(Array(Text.clean(s).unicodeScalars), Array(s.unicodeScalars), s)
        }
        XCTAssertEqual(Text.clean(String(repeating: "字", count: 60)).count, 48)
    }
}
