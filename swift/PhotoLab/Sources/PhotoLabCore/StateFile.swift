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

    /// Renames `settings.json` to the first free `settings-damaged.json`, `-2` ... next to it; nil when it stays.
    public static func setAside(_ url: URL) -> URL? {
        let dir = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent + "-damaged." + url.pathExtension
        for n in 1...999 {
            let to = dir.appendingPathComponent(n == 1 ? name : Files.numberedName(name, n))
            let err = Renderer.renameExclusively(url, to)
            if err == 0 { return to }
            if err != EEXIST { return nil }
        }
        return nil
    }
}
