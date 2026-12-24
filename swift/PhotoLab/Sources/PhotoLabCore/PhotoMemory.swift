import Foundation

/// How the last export of a photo ended.
public enum ExportMark: Equatable, Sendable { case none, done, failed, skipped }

/// Ticks and export marks of every photo seen in this run, listed now or not: showing another source and coming
/// back, or listing the same one again, must not lose them.
public struct PhotoMemory: Sendable {
    public private(set) var ticks: [URL: Bool]
    private var marks: [URL: ExportMark] = [:]

    public init(ticks: [URL: Bool] = [:]) { self.ticks = ticks }

    /// Photos not seen before are ticked and have no mark.
    public func ticked(_ url: URL) -> Bool { ticks[url] ?? true }
    public func mark(_ url: URL) -> ExportMark { marks[url] ?? .none }

    public mutating func setTicks(_ new: [URL: Bool]) { ticks.merge(new) { $1 } }
    public mutating func setMark(_ mark: ExportMark, for url: URL) { marks[url] = mark == .none ? nil : mark }

    /// An export of `urls` starts: what the last one did with these photos no longer counts, the others keep theirs.
    public mutating func startExport(of urls: [URL]) { for u in urls { marks[u] = nil } }

    /// Another output folder: the marks were about the old one.
    public mutating func clearMarks() { marks = [:] }

    /// The ticks of an undo step; the marks stay.
    public mutating func restoreTicks(_ old: [URL: Bool]) { ticks = old }
}
