import CryptoKit
import Foundation

/// The free film LUT pack the app can download: Pat David's G'MIC film emulations (CC BY-SA 4.0) as collected in
/// YahiaAngelo/Film-Luts, pinned to one commit and checked file by file (`files`, LUTPackFiles.swift).
/// Saved as `<luts>/film/<folder>/<file>.cube`; a stored LUT name is then "film/<folder>/<file>.cube".
public enum LUTPack {
    public static let commit = "af957b631a304e6be94778b96cb3395de3438e9f"
    public static let credit = "底片 LUT：Pat David（CC BY-SA 4.0），取自 YahiaAngelo/Film-Luts"
    public static let root = "film"

    public struct Category: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let folders: [String]
    }

    public static let categories: [Category] = [
        Category(id: "negative", title: "負片", folders: ["negative_new", "negative_color", "negative_old"]),
        Category(id: "slide", title: "正片", folders: ["colorslide"]),
        Category(id: "bw", title: "黑白", folders: ["bw"]),
        Category(id: "instant", title: "拍立得", folders: ["instant_consumer", "instant_pro"]),
        Category(id: "fuji", title: "Fuji 機身模擬", folders: ["fujixtransiii"]),
    ]

    public struct Variant: Sendable, Hashable {
        public let label: String        // "標準", "冷 +", …
        public let name: String         // stored LUT name, "film/bw/kodak_tri-x_400.cube"
    }

    /// One film and its variants (exposure / warmth versions of the same stock), standard first.
    public struct Film: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let variants: [Variant]
    }

    /// Stored name of a pack file ("bw/x.cube" -> "film/bw/x.cube").
    public static func name(of path: String) -> String { root + "/" + path }

    public static func remoteURL(_ path: String) -> URL {
        URL(string: "https://raw.githubusercontent.com/YahiaAngelo/Film-Luts/\(commit)/luts/\(path)")!
    }

    /// Downloaded bytes are kept only when they are exactly the pinned file and a valid table.
    public static func verify(_ data: Data, sha256: String) -> Bool {
        guard data.count <= CubeLUT.maxFileBytes,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256 else { return false }
        return (try? CubeLUT.parse(data)) != nil
    }

    static let folders: Set<String> = Set(categories.flatMap(\.folders))

    /// The films of a category whose files are installed (`installed` holds stored names).
    public static func films(in category: Category, installed: Set<String>) -> [Film] {
        var order: [String] = []
        var groups: [String: (title: String, variants: [Variant])] = [:]
        for folder in category.folders {
            for f in files where f.path.hasPrefix(folder + "/") && installed.contains(name(of: f.path)) {
                let file = String(f.path.dropFirst(folder.count + 1).dropLast(5))     // without ".cube"
                let (base, variant) = split(file)
                // the same stock in the old negative set is kept apart from the new one
                let key = folder == "negative_old" ? "old/" + base : base
                if groups[key] == nil {
                    order.append(key)
                    groups[key] = (displayName(base) + (folder == "negative_old" ? "（舊版）" : ""), [])
                }
                groups[key]!.variants.append(Variant(label: variant, name: name(of: f.path)))
            }
        }
        return order.map { k in
            let g = groups[k]!
            let sorted = g.variants.sorted { rank($0.label) < rank($1.label) }
            return Film(id: k, title: g.title, variants: sorted)
        }
    }

    /// The film and variant a stored name belongs to, for showing the current choice.
    public static func film(containing name: String, installed: Set<String>) -> Film? {
        for c in categories {
            if let f = films(in: c, installed: installed).first(where: { $0.variants.contains { $0.name == name } }) {
                return f
            }
        }
        return nil
    }

    static let modifiers: Set<String> = ["-", "--", "---", "+", "++", "+++", "alt", "cold", "cool", "warm"]

    /// "kodak_portra_400_cold_++" -> ("kodak_portra_400", "冷 ++").
    static func split(_ file: String) -> (base: String, variant: String) {
        var parts = file.split(separator: "_").map(String.init)
        var mods: [String] = []
        while parts.count > 1, let last = parts.last, modifiers.contains(last) { mods.insert(parts.removeLast(), at: 0) }
        let words = ["cold": "冷", "cool": "冷", "warm": "暖", "alt": "另版"]
        let label = mods.map { words[$0] ?? $0.replacingOccurrences(of: "-", with: "−") }.joined(separator: " ")
        return (parts.joined(separator: "_"), label.isEmpty ? "標準" : label)
    }

    /// Plain tone first, then cold, warm, alternate; within a tone darkest to brightest.
    static func rank(_ label: String) -> Int {
        let words = label.split(separator: " ").map(String.init)
        let tone = words.contains("冷") ? 1 : words.contains("暖") ? 2 : words.contains("另版") ? 3 : 0
        let exposure = words.reduce(0) { n, w in
            w.allSatisfy { $0 == "+" } ? n + w.count : w.allSatisfy { $0 == "−" } ? n - w.count : n
        }
        return tone * 100 + exposure
    }

    static let keepCase: Set<String> = ["pan", "pro", "neg", "std", "hi", "early", "plus", "tonal", "expired", "time",
                                        "zero", "mono", "sepia", "classic", "chrome", "ortho", "retro"]

    /// "kodak_tri-x_400" -> "Kodak Tri-X 400"; Fuji body simulations lose their "fuji_xtrans_iii_" prefix.
    static func displayName(_ base: String) -> String {
        var b = base
        if b.hasPrefix("fuji_xtrans_iii_") { b = String(b.dropFirst("fuji_xtrans_iii_".count)) }
        return b.split(separator: "_").map { word -> String in
            let w = String(word)
            if w.contains(where: \.isNumber) { return w.uppercased() }
            if w.count <= 3, w.allSatisfy(\.isLetter), !keepCase.contains(w) { return w.uppercased() }
            return w.split(separator: "-", omittingEmptySubsequences: false)
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
        }.joined(separator: " ")
    }
}
