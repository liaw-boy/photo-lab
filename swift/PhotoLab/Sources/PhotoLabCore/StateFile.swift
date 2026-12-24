import Foundation

/// Reading the app's own JSON file without ever losing it: "there is none yet" and "there is one that cannot be
/// used" are different answers, because the app saves over the file later.
public enum StateFile {
    public enum Content {
        case missing
        case object([String: Any])
        case unusable
    }

    public static func read(_ url: URL, maxBytes: Int) -> Content {
        var st = stat()
        guard stat(url.path, &st) == 0 else { return errno == ENOENT ? .missing : .unusable }
        guard st.st_size > 0, Int(st.st_size) <= maxBytes, let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .unusable }
        return .object(obj)
    }

    /// Whether saving over a readable file would lose something in it: a part of the wrong type, or more presets,
    /// folders or imported photos than were taken over. A part that is not there (an older file) loses nothing.
    public static func losesParts(_ object: [String: Any], keptPresets: Int, folders: Int, imported: Int) -> Bool {
        if let s = object["settings"], !(s is [String: Any]) { return true }
        if let p = object["presets"], (p as? [String: Any])?.count != keptPresets { return true }
        if let f = object["folders"] ?? object["sources"], (f as? [Any])?.count != folders { return true }
        if let i = object["imported"], (i as? [Any])?.count != imported { return true }
        return false
    }

    /// Copies `settings.json` to the first free `settings-damaged.json`, `-2` ... next to it (or finds the same copy
    /// there from an earlier start); nil when that fails.
    public static func copyAside(_ url: URL) -> URL? {
        let fm = FileManager.default
        return firstFree(url) { to in
            if fm.contentsEqual(atPath: url.path, andPath: to.path) { return 0 }
            do { try fm.copyItem(at: url, to: to); return 0 }                  // never replaces a file
            catch { return (error as? CocoaError)?.code == .fileWriteFileExists ? EEXIST : EIO }
        }
    }

    /// Renames `settings.json` to the first free `settings-damaged.json`, `-2` ... next to it; nil when it stays.
    public static func setAside(_ url: URL) -> URL? {
        firstFree(url) { Renderer.renameExclusively(url, $0) }
    }

    /// The first name `put` accepts (0; EEXIST tries the next one, any other errno gives up).
    private static func firstFree(_ url: URL, put: (URL) -> Int32) -> URL? {
        let dir = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent + "-damaged." + url.pathExtension
        for n in 1...999 {
            let to = dir.appendingPathComponent(n == 1 ? name : Files.numberedName(name, n))
            let err = put(to)
            if err == 0 { return to }
            if err != EEXIST { return nil }
        }
        return nil
    }
}
