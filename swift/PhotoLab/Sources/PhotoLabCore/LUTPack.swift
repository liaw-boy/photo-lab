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
        /// File-name prefixes this category keeps (brand view); nil keeps every file of its folders.
        public var brands: [String]? = nil

        public func contains(_ path: String) -> Bool {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count == 2, folders.contains(parts[0]) else { return false }
            return brands.map { $0.contains { parts[1].hasPrefix($0 + "_") } } ?? true
        }
    }

    public static let categories: [Category] = [
        Category(id: "negative", title: "負片", folders: ["negative_new", "negative_color", "negative_old"]),
        Category(id: "slide", title: "正片", folders: ["colorslide"]),
        Category(id: "bw", title: "黑白", folders: ["bw"]),
        Category(id: "instant", title: "拍立得", folders: ["instant_consumer", "instant_pro"]),
        Category(id: "fuji", title: "Fuji 機身模擬", folders: ["fujixtransiii"]),
    ]

    /// The same files by maker (every file name starts with it).
    public static let brands: [Category] = {
        let all = categories.flatMap(\.folders)
        return [("kodak", "Kodak", ["kodak"]), ("fujifilm", "Fujifilm", ["fuji"]), ("polaroid", "Polaroid", ["polaroid"]),
                ("ilford", "Ilford", ["ilford"]), ("agfa", "Agfa", ["agfa"]), ("other", "Lomography・Rollei", ["lomography", "rollei"])]
            .map { Category(id: "brand." + $0.0, title: $0.1, folders: all, brands: $0.2) }
    }()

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

    /// Pack files that are not installed yet (a cancelled or partly failed download goes on with these).
    public static func missing(installed: Set<String>) -> [(path: String, sha256: String)] {
        files.filter { !installed.contains(name(of: $0.path)) }
    }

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
            for f in files where f.path.hasPrefix(folder + "/") && category.contains(f.path)
                                 && installed.contains(name(of: f.path)) {
                let file = String(f.path.dropFirst(folder.count + 1).dropLast(5))     // without ".cube"
                let (base, variant) = split(file)
                // the same stock in another folder (old negative set, B&W, slide …) is a separate film
                let key = folder + "/" + base
                if groups[key] == nil {
                    order.append(key)
                    groups[key] = (displayName(base) + (folder == "negative_old" ? "（舊版）" : ""), [])
                }
                groups[key]!.variants.append(Variant(label: variant, name: name(of: f.path)))
            }
        }
        // brand view mixes folders: a stock found in two of them says which type each one is
        let titles = order.map { groups[$0]!.title }
        let films = order.map { k in
            var g = groups[k]!
            if titles.filter({ $0 == g.title }).count > 1, let type = categories.first(where: { $0.folders.contains(String(k.split(separator: "/")[0])) }) {
                g.title += "（\(type.title)）"
            }
            let sorted = g.variants.sorted { rank($0.label) < rank($1.label) }
            return Film(id: k, title: g.title, variants: sorted)
        }
        // by maker the folders interleave: alphabetical keeps a stock's versions together
        // (in the app's own language, not the system's, so the order and the previews are the same on every Mac)
        return category.brands == nil ? films : films.sorted {
            $0.title.compare($1.title, options: [.caseInsensitive, .numeric, .widthInsensitive], range: nil,
                             locale: Locale(identifier: "zh_Hant_TW")) == .orderedAscending
        }
    }

    /// Black and white stocks filed outside "bw/" (found by reading the pack's tables: grey output only).
    static let greyStocks = ["fuji_xtrans_iii_acros", "fuji_xtrans_iii_mono", "fuji_fp-3000b", "fuji_neopan_1600",
                             "ilford_", "kodak_tmax_3200", "kodak_tri-x_400", "polaroid_665", "polaroid_px-100uv+"]

    /// The film shown as a group's preview: the first colour one, or the first when the group is all black and white.
    public static func cover(of c: Category, installed: Set<String>) -> Film? {
        let all = films(in: c, installed: installed)
        return all.first { film in
            let file = film.id.split(separator: "/").last ?? ""
            return !film.id.hasPrefix("bw/") && !greyStocks.contains { file.hasPrefix($0) }
        } ?? all.first
    }

    /// Second level: the category split by the other axis (a type by maker, a maker by type), installed groups only.
    public static func subgroups(of c: Category, installed: Set<String>) -> [Category] {
        let other = c.brands == nil ? brands : categories
        return other.compactMap { o in
            let sub = Category(id: c.id + "|" + o.id, title: o.title,
                               folders: c.folders.filter(o.folders.contains), brands: c.brands ?? o.brands)
            return films(in: sub, installed: installed).isEmpty ? nil : sub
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
