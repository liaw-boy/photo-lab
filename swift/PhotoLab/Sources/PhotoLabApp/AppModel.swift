import UniformTypeIdentifiers
import AppKit
import Foundation
import Observation
import PhotoLabCore

struct PhotoItem: Identifiable, Equatable {
    let url: URL
    var id: URL { url }
    var name: String { url.lastPathComponent }
    var checked = true
    var thumb: NSImage?
    var unreadable = false
    var mark = ExportMark.none
}

/// Which photos the strip shows.
enum SourceView: Equatable {
    case all
    case imported
    case folder(URL)

    var key: String {
        switch self {
        case .all: return "all"
        case .imported: return "imported"
        case .folder(let u): return "folder:" + u.path
        }
    }

    init(key: String) {
        if key == "imported" { self = .imported }
        else if key.hasPrefix("folder:") { self = .folder(URL(fileURLWithPath: String(key.dropFirst(7)))) }
        else { self = .all }
    }
}

struct OverwritePrompt: Identifiable {
    let id = UUID()
    let existing: Int
    let different: Int
    let numbered: Int          // new outputs that get -2, -3 ... (another file already has the plain name)
    let legacy: Int            // of `existing`: outputs from before 1.2, matched by name only
    let items: [PhotoItem]     // the photos counted above: the answer applies to these, not to a later selection
    let out: URL
    let settings: Settings     // as they were when 匯出 was pressed
}

/// What an export does with an output file that already exists (Lightroom's 既有檔案).
extension ExistingFiles {
    var label: String {
        switch self {
        case .ask: return "每次詢問"
        case .rename: return "自動改名（-2）"
        case .overwrite: return "覆蓋"
        case .skip: return "略過"
        }
    }
}

/// Where logos/ and fonts/ are: PHOTOLAB_ROOT, the repository this binary was built in, or Application Support.
/// The user's `.cube` files (next to settings.json), loaded once per file version; used from render tasks too.
enum LUTStore {
    static var dir: URL { SavedState.fileURL.deletingLastPathComponent().appendingPathComponent("luts", isDirectory: true) }

    private struct Entry { let stamp: [AnyHashable]; let lut: CubeLUT? }
    nonisolated(unsafe) private static var cache: [String: Entry] = [:]
    private static let lock = NSLock()

    static func names() -> [String] { LUTLibrary.names(in: dir) }

    /// The table for a stored name; nil when it is missing, unsafe or not a valid `.cube`.
    static func load(_ name: String) -> CubeLUT? {
        guard let url = LUTLibrary.url(for: name, in: dir),
              let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              (a[.type] as? FileAttributeType) == .typeRegular else { return nil }
        let stamp: [AnyHashable] = [a[.modificationDate] as? Date ?? .distantPast, a[.size] as? Int ?? -1]
        lock.lock(); defer { lock.unlock() }
        if let e = cache[name], e.stamp == stamp { return e.lut }
        let lut = try? CubeLUT.load(url: url)
        if cache.count > 16 { cache.removeAll() }
        cache[name] = Entry(stamp: stamp, lut: lut)
        return lut
    }
}

enum AppPaths {
    /// The app icon picture: inside the .app bundle, or assets/ of the repository during development.
    static func iconURL() -> URL {
        if let u = Bundle.main.url(forResource: "icon_1024", withExtension: "png") { return u }
        return resources().logosDir.deletingLastPathComponent().appendingPathComponent("assets/icon_1024.png")
    }

    /// "1.0.0": from the bundle's Info.plist, or the VERSION file of the repository.
    static var version: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !v.isEmpty { return v }
        let url = resources().logosDir.deletingLastPathComponent().appendingPathComponent("VERSION")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.count <= 20 && v.allSatisfy({ $0.isNumber || $0 == "." }) ? v : ""
    }

    static func resources() -> Resources {
        let fm = FileManager.default
        var roots: [URL] = []
        // a packaged app uses only what it carries (or Application Support): no environment / parent folder lookup
        let packaged = Bundle.main.bundlePath.hasSuffix(".app")
        if !packaged, let env = ProcessInfo.processInfo.environment["PHOTOLAB_ROOT"] {
            roots.append(URL(fileURLWithPath: env))
        }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<(packaged ? 0 : 8) {
            roots.append(dir)
            dir.deleteLastPathComponent()
        }
        for r in roots where fm.fileExists(atPath: r.appendingPathComponent("logos").path)
            && fm.fileExists(atPath: r.appendingPathComponent("python").path) {
            return Resources(logosDir: r.appendingPathComponent("logos"), fontsDir: r.appendingPathComponent("fonts"))
        }
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Photo_Lab")
        // the user's own logos win; otherwise a personal build carries the ones that were next to it (package.sh)
        let supportLogos = (try? fm.contentsOfDirectory(atPath: support.appendingPathComponent("logos").path)) ?? []
        if supportLogos.isEmpty, let res = Bundle.main.resourceURL,
           fm.fileExists(atPath: res.appendingPathComponent("logos").path) {
            return Resources(logosDir: res.appendingPathComponent("logos"), fontsDir: res.appendingPathComponent("fonts"))
        }
        return Resources(logosDir: support.appendingPathComponent("logos"),
                         fontsDir: support.appendingPathComponent("fonts"))
    }
}

@MainActor
@Observable
final class AppModel {
    static let maxPhotos = 2000

    var settings = Settings() {
        didSet {
            guard settings != oldValue else { return }
            if !restoring {
                history.record(Snapshot(settings: oldValue, preset: presetName, styleBase: styleBase),
                               key: PaperSlider.edit?.key ?? Self.typedChange(oldValue, settings),
                               window: PaperSlider.edit?.window ?? 1, at: ProcessInfo.processInfo.systemUptime)
            }
            if settings.layout != "custom" { styleBase = nil }
            schedulePreview(); scheduleSave()
        }
    }
    var presets: [String: [String: Any]] = [:] { didSet { scheduleSave() } }
    var presetName = Presets.placeholder
    /// The one-click look a custom style was started from (shown next to its name; cleared when a layout is picked).
    var styleBase: String?
    var folders: [URL] = [] { didSet { scheduleSave() } }
    var imported: [URL] = [] { didSet { scheduleSave() } }
    var view: SourceView = .all { didSet { if view != oldValue { scheduleSave(); reloadPhotos() } } }
    var folderCounts: [URL: Int] = [:]
    var appearance = "light" { didSet { if appearance != oldValue { applyAppearance(); scheduleSave() } } }

    /// Light by default (also on a dark system); 外觀 menu: 淺色 / 深色 / 跟隨系統. For the whole app, so that alerts
    /// and open panels match the windows.
    func applyAppearance() {
        NSApp?.appearance = appearance == "system" ? nil : NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
    }
    /// Height of a thumbnail in the strip (points); the strip and the tiles follow it.
    var thumbHeight = 100.0 { didSet { if thumbHeight != oldValue { scheduleSave() } } }
    static let thumbRange = 56.0...180.0
    var photos: [PhotoItem] = []
    var selected: URL? { didSet { if selected != oldValue { loadPreviewSource() } } }
    var outputDir: URL? {
        didSet {
            guard outputDir != oldValue else { return }
            for i in photos.indices { photos[i].mark = .none }   // marks were about the old folder
            memory.clearMarks()
            exportedCounts = [:]
            importedExported = nil
            scheduleSave()
        }
    }
    var existingFiles = ExistingFiles.ask { didSet { if existingFiles != oldValue { scheduleSave() } } }
    /// Photos per source folder, and how many of them have an output in the current output folder.
    var exportedCounts: [URL: Int] = [:]
    var importedExported: Int?
    var importedCount: Int?                 // imported photos that still exist
    private var countsGeneration = 0
    /// The source manager is open: counts also include 已輸出.
    var countsShowExported = false
    /// Shown once in an alert when the app starts (a problem the user must know about).
    var startupWarning: String?
    private(set) var planning = false       // an export is being planned (scanning the output folder)
    /// Key of the source IDs written into outputs; made once per Mac (see `SourceKeyStore`).
    private(set) var sourceKey = Data()
    private let sourceIDs = SourceIDCache()
    var preview: NSImage?
    /// `preview` is without the film look: only a change of this fades. Fading from photo to photo would draw two
    /// window-sized pictures for every frame of it, each time an arrow key is pressed.
    private(set) var previewIsOriginal = false
    private static let emptyNote = "還沒有照片：把資料夾或照片拖進這個視窗，或用下面的按鈕加入"
    static let loadingNote = "載入中…"
    var previewNote = AppModel.loadingNote
    var status = ""
    var exporting = false
    var progress = 0.0
    var overwritePrompt: OverwritePrompt?
    /// Output folder of the last finished export (for 在 Finder 顯示).
    var lastExportDir: URL?
    /// Every settings change, for 復原 / 重做.
    private var history = History<Snapshot>()
    private var restoring = false
    /// The 儲存預設 name field is open: ⌘Z belongs to its text.
    var namingPreset = false
    /// Any dialog is open: its question is about the settings of that moment, so no undo behind it.
    var dialogOpen = false
    var fonts: [(key: String, label: String)] = []
    /// Pixels available to the preview (view size x screen scale); the render is reduced to fit it exactly.
    var previewTarget = CGSize(width: 1400, height: 1400) { didSet { if previewTarget != oldValue { requestPreview() } } }
    /// 1 = the whole picture fits the window; larger values render more pixels and let the view scroll.
    var zoom = 1.0 { didSet { if zoom != oldValue { requestPreview() } } }
    static let zoomRange = 1.0...6.0
    /// While held: the preview without the film look, to compare.
    var showOriginal = false { didSet { if showOriginal != oldValue { schedulePreview() } } }
    private var previewSourceEdge = 0

    private var saveTask: Task<Void, Never>?
    private var keepStateFile = false
    private var previewSource: CGImage?
    private(set) var previewURL: URL?       // the photo of `previewSource`
    /// The photo is taking a while to read (very large file, slow disk): the picture on screen is still the old one.
    private(set) var previewSlow = false
    private var slowTask: Task<Void, Never>?
    private(set) var previewInfo = PhotoInfo.sample
    private var previewTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var listTask: Task<Void, Never>?
    private var thumbTask: Task<Void, Never>?
    private var memory = PhotoMemory()
    /// What `add` could not take; shown once the new list is there (listing sets the status line).
    private var notice = ""
    let resources = AppPaths.resources()

    /// The app's icon (the same picture the Python version uses), found next to the logos / fonts folders.
    let appIcon: NSImage? = NSImage(contentsOf: AppPaths.iconURL())

    /// The same picture with its transparent margin trimmed (the Dock icon keeps the margin macOS expects), so the
    /// rounded square fills its box in the side panel.
    @ObservationIgnored let headerIcon: NSImage? = {
        guard let icon = NSImage(contentsOf: AppPaths.iconURL()),
              let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let m = Int(Double(cg.width) * 0.1)   // the transparent margin; the view clips the corners rounder than the artwork's own
        let rect = CGRect(x: m, y: m, width: cg.width - 2 * m, height: cg.height - 2 * m)
        guard let cropped = cg.cropping(to: rect) else { return icon }
        return NSImage(cgImage: cropped, size: NSSize(width: 40, height: 40))
    }()

    var checkedCount: Int { photos.filter(\.checked).count }
    var allChecked: Bool { !photos.isEmpty && photos.allSatisfy(\.checked) }
    var viewLabel: String {
        switch view {
        case .all: return "全部照片"
        case .imported: return "已匯入"
        case .folder(let u): return u.lastPathComponent
        }
    }

    init() {
        let saved = SavedState.load()
        settings = saved.settings
        presets = saved.presets
        if let p = saved.outputDir { outputDir = URL(fileURLWithPath: p, isDirectory: true) }
        existingFiles = saved.existingFiles
        let (key, kept) = SourceKeyStore.load()
        sourceKey = key
        startupWarning = saved.warning
        keepStateFile = saved.keepFile
        if !kept {
            startupWarning = (saved.warning.map { $0 + "\n\n" } ?? "") + "讀不到來源金鑰檔（Application Support/Photo_Lab/source.key），已改用這次專用的金鑰。"
                + "這次匯出的照片，之後不會被認成同一張（只會另存 -2、-3…，不會覆蓋）。"
                + "金鑰檔沒有被更動；如果它損壞了，可以移走它，下次啟動會建立新的。"
        }
        folders = saved.folders.map { URL(fileURLWithPath: $0, isDirectory: true) }
        imported = saved.imported.map { URL(fileURLWithPath: $0) }
        view = SourceView(key: saved.view)
        appearance = saved.appearance
        thumbHeight = saved.thumbHeight
        fonts = FooterSpec.availableFonts(resources: resources)
        history = History()                     // loading the saved settings is not a step
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        Task.detached(priority: .background) { ThumbCache.prune() }
    }

    // MARK: persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard !keepStateFile else { return }
        var st = SavedState()
        st.settings = settings
        st.outputDir = outputDir?.path
        st.existingFiles = existingFiles
        st.folders = folders.map(\.path)
        st.imported = imported.map(\.path)
        st.view = view.key
        st.appearance = appearance
        st.thumbHeight = thumbHeight
        st.presets = presets
        if !st.save() { status = "設定無法儲存，請檢查磁碟空間與權限" }
    }

    // MARK: sources

    /// Folders and photos from the open panel, drag & drop or the command line.
    func add(urls: [URL]) {
        var lastFolder: URL?
        var files: [URL] = []
        var notes: [String] = [], unsupported = 0, folderLimit = false
        for u in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let f = u.standardizedFileURL
                if !folders.contains(where: { $0.standardizedFileURL == f }) {
                    guard folders.count < SavedState.maxFolders else {
                        folderLimit = true
                        continue
                    }
                    folders.append(f)
                }
                lastFolder = f
            } else if Files.extensions.contains(u.pathExtension.lowercased()), !u.lastPathComponent.hasPrefix(".") {
                files.append(u.standardizedFileURL)
            } else {
                unsupported += 1
            }
        }
        if !files.isEmpty {
            var set = Set(imported)
            let new = files.filter { set.insert($0).inserted }
            let taken = new.prefix(max(0, SavedState.maxImported - imported.count))
            imported += taken
            if taken.count < new.count {
                notes.append("已匯入的照片達上限 \(SavedState.maxImported) 張，有 \(new.count - taken.count) 張沒有加入")
            }
        }
        if folderLimit { notes.append("來源資料夾已達上限 \(SavedState.maxFolders) 個") }
        if unsupported > 0 { notes.append("\(unsupported) 個檔案不支援（可用 JPEG / PNG / TIFF / HEIC）") }
        let text = notes.joined(separator: "；")
        if !text.isEmpty { status = text }
        // kept only for a listing that starts below or is still running: a later one must not bring it back
        notice = lastFolder != nil || !files.isEmpty || listTask != nil ? text : ""
        if let lastFolder { view = .folder(lastFolder); reloadPhotos() }
        else if !files.isEmpty { view = .imported; reloadPhotos() }
        refreshCounts()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "加入資料夾"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(urls: panel.urls) }
    }

    func choosePhotos() {
        let panel = NSOpenPanel()
        panel.title = "匯入照片"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.jpeg, .png, .tiff, .heic, .heif]
        if panel.runModal() == .OK { add(urls: panel.urls) }
    }

    func removeFolder(_ url: URL) {
        folders.removeAll { $0 == url }
        folderCounts[url] = nil
        if view == .folder(url) { view = .all }
        else { reloadPhotos() }
    }

    func clearImported() {
        imported = []
        if view == .imported { view = .all } else { reloadPhotos() }
    }

    /// 復原移除 in the source manager. Sources added since the removal (the menu works behind it) stay.
    func restoreSources(folders f: [URL], imported i: [URL]) {
        folders = Files.restored(f, current: folders, limit: SavedState.maxFolders)
        imported = Files.restored(i, current: imported, limit: SavedState.maxImported)
        let left = Set(f).subtracting(folders).count + Set(i).subtracting(imported).count
        if left > 0 { notice = "來源已達上限，有 \(left) 個沒有放回" }
        refreshCounts()
        reloadPhotos()
    }

    func clearMissing() {
        folders = folders.filter { FileManager.default.fileExists(atPath: $0.path) }
        imported = imported.filter { FileManager.default.fileExists(atPath: $0.path) }
        refreshCounts()
        reloadPhotos()
    }

    /// Photos per folder; with `exported` (the source manager asks for it when it opens) also how many of them
    /// already have their own output in the current output folder (`ExportPlan.exported`), which reads the
    /// headers of the outputs there. In the background; a newer request wins over an older one still running.
    func refreshCounts(exported: Bool? = nil) {
        let exported = exported ?? countsShowExported
        countsGeneration += 1
        let generation = countsGeneration
        let list = folders, imp = imported, out = exported ? outputDir : nil, key = sourceKey, cache = sourceIDs
        if !exported { exportedCounts = [:]; importedExported = nil }
        Task.detached(priority: .utility) { [weak self] in
            var files: [URL: [URL]] = [:]
            for f in list { files[f] = Files.photos(in: f) }
            let impFiles = imp.filter { FileManager.default.fileExists(atPath: $0.path) }
            var counts: [URL: Int] = [:], done: [URL: Int] = [:]
            var impDone: Int?
            for (f, fs) in files { counts[f] = fs.count }
            if let out {
                let all = list.flatMap { files[$0] ?? [] } + impFiles      // the order of 全部照片
                let index = ExportPlan.scan(out, stems: Set(all.map(ExportPlan.stem(for:))))
                let has = ExportPlan.exported(sources: all, id: { cache.id(for: $0, key: key) }, index: index)
                for (f, fs) in files { done[f] = fs.filter { has[$0] == true }.count }
                impDone = impFiles.filter { has[$0] == true }.count
            }
            let (c, d, i, ic) = (counts, done, impDone, impFiles.count)
            guard let model = self else { return }
            await MainActor.run {
                guard generation == model.countsGeneration else { return }   // an older request: drop it
                model.folderCounts = c
                model.importedCount = ic
                if out != nil { model.exportedCounts = d; model.importedExported = i }
            }
        }
    }

    /// Lists the photos of the current view in the background, keeping the ticks and marks of those already known.
    func reloadPhotos() {
        let v = view, fs = folders, imp = imported
        listTask?.cancel()
        listTask = Task.detached(priority: .userInitiated) { [weak self] in
            var urls: [URL] = []
            switch v {
            case .all:
                for f in fs { urls += Files.photos(in: f) }
                urls += imp.filter { FileManager.default.fileExists(atPath: $0.path) }
            case .imported:
                urls = imp.filter { FileManager.default.fileExists(atPath: $0.path) }
            case .folder(let f):
                urls = Files.photos(in: f)
            }
            var seen = Set<URL>()
            urls = urls.filter { seen.insert($0.standardizedFileURL).inserted }
            let total = urls.count
            urls = Array(urls.prefix(AppModel.maxPhotos))
            if Task.isCancelled { return }
            guard let model = self else { return }
            await MainActor.run { if !Task.isCancelled { model.show(urls, total: total) } }
        }
    }

    private func show(_ urls: [URL], total: Int) {
        listTask = nil
        let wasEmpty = photos.isEmpty
        memory.setTicks(currentTicks)                           // now, not when the listing started: ticks go on meanwhile
        let known = Dictionary(photos.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        photos = urls.map { u in
            var item = known[u] ?? PhotoItem(url: u)            // with its thumbnail; `loadThumbs` refreshes it
            item.checked = memory.ticked(u)
            item.mark = memory.mark(u)
            return item
        }
        let noSource = folders.isEmpty && imported.isEmpty
        status = !notice.isEmpty ? notice : photos.isEmpty ? (noSource ? "" : "這裡沒有可用的照片")
            : total > photos.count ? "共 \(total) 張，只載入前 \(photos.count) 張（上限）；請改選單一資料夾"
            : ""
        notice = ""
        if selected == nil || !photos.contains(where: { $0.url == selected }) { selected = photos.first?.url }
        if photos.isEmpty {
            previewSource = nil
            previewURL = nil
            slowTask?.cancel()
            previewSlow = false
            schedulePreview()
            previewNote = noSource ? Self.emptyNote : "這裡沒有 JPEG / PNG / TIFF / HEIC 照片"
        } else if wasEmpty {
            previewNote = Self.loadingNote
        }
        loadThumbs()
    }

    private func loadThumbs() {
        let urls = photos.map(\.url)
        thumbTask?.cancel()
        thumbTask = Task.detached(priority: .utility) { [weak self] in
            for url in urls {
                if Task.isCancelled { return }
                let img = ThumbCache.thumbnail(for: url, maxEdge: 360)
                    .map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
                guard let model = self else { return }
                await MainActor.run {
                    guard let i = model.photos.firstIndex(where: { $0.url == url }) else { return }
                    model.photos[i].thumb = img
                    model.photos[i].unreadable = img == nil
                }
            }
        }
    }

    func toggleAll() {
        let all = photos.allSatisfy(\.checked)
        for i in photos.indices { photos[i].checked = !all }
    }

    /// 重設: back to the plain look - a white border only (no rounded corners, no camera footer) - with every photo
    /// ticked again and the 完成 / 失敗 / 略過 marks cleared. Sources and the output folder stay.
    func reset() {
        history.record(snapshot(checks: true), key: nil, at: ProcessInfo.processInfo.systemUptime)
        restoring = true
        settings = Settings()
        restoring = false
        presetName = Presets.placeholder
        styleBase = nil
        for i in photos.indices { photos[i].checked = true; photos[i].mark = .none }
        memory = PhotoMemory()
        zoom = 1
        status = "已重設：只加白邊（⌘Z 可復原）"
    }

    // MARK: undo

    /// `checked` (of every source, not only the ones on screen) only for 重設, the one step that also changes the ticks.
    private struct Snapshot {
        var settings: Settings
        var preset: String
        var styleBase: String?
        var checked: [URL: Bool]?
    }

    private func snapshot(checks: Bool) -> Snapshot {
        Snapshot(settings: settings, preset: presetName, styleBase: styleBase,
                 checked: checks ? memory.ticks.merging(currentTicks) { $1 } : nil)
    }

    private var currentTicks: [URL: Bool] {
        Dictionary(photos.map { ($0.url, $0.checked) }, uniquingKeysWith: { a, _ in a })
    }

    /// The setting the text field or the colour picker is changing; nil for any other change.
    private static func typedChange(_ a: Settings, _ b: Settings) -> String? {
        let old = a.json, new = b.json
        let changed = old.keys.filter { k in !(old[k] as AnyObject).isEqual(new[k] as AnyObject) }
        guard changed.count == 1, let key = changed.first,
              ["custom_text", "custom_color"].contains(key) else { return nil }
        return key
    }

    /// Not while an export is being planned or a dialog is open: they go by the settings of that moment.
    var canUndo: Bool { history.canUndo && !planning && !dialogOpen && overwritePrompt == nil }
    var canRedo: Bool { history.canRedo && !planning && !dialogOpen && overwritePrompt == nil }

    func undo() {
        guard canUndo, let s = history.undo({ snapshot(checks: $0.checked != nil) }) else { return }
        restore(s)
        status = "已復原"
    }

    func redo() {
        guard canRedo, let s = history.redo({ snapshot(checks: $0.checked != nil) }) else { return }
        restore(s)
        status = "已重做"
    }

    private func restore(_ s: Snapshot) {
        restoring = true
        settings = s.settings
        restoring = false
        styleBase = s.styleBase
        presetName = presetNames.contains(s.preset) ? s.preset : Presets.placeholder    // it may be deleted by now
        if let checked = s.checked {
            memory.restoreTicks(checked)
            for i in photos.indices { photos[i].checked = memory.ticked(photos[i].url) }
        }
    }

    /// Ticks one photo and unticks the rest.
    func checkOnly(_ url: URL) {
        for i in photos.indices { photos[i].checked = photos[i].url == url }
    }

    /// File names that occur more than once in the list (photos of different folders): their tiles show the folder.
    var duplicateNames: Set<String> {
        var seen = Set<String>(), dup = Set<String>()
        for p in photos where !seen.insert(p.name).inserted { dup.insert(p.name) }
        return dup
    }

    /// ← / →: the previous / next photo of the strip.
    func selectStep(_ d: Int) {
        guard !photos.isEmpty else { return }
        let at = photos.firstIndex(where: { $0.url == selected }) ?? (d > 0 ? -1 : photos.count)
        selected = photos[min(photos.count - 1, max(0, at + d))].url
    }

    /// Space: tick / untick the selected photo.
    func toggleSelectedChecked() {
        guard let i = photos.firstIndex(where: { $0.url == selected }) else { return }
        photos[i].checked.toggle()
    }

    /// Selects the next photo whose export failed, starting again from the first one.
    func selectNextFailed() {
        let at = photos.firstIndex { $0.url == selected } ?? -1
        let failed = photos.indices.filter { photos[$0].mark == .failed }
        if let i = failed.first(where: { $0 > at }) ?? failed.first { selected = photos[i].url }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    // MARK: presets

    var presetNames: [String] { Presets.builtinNames + presets.keys.sorted() }

    func applyPreset(_ name: String) {
        if let b = Presets.builtin.first(where: { $0.name == name }) {
            var s = settings
            Presets.applyBuiltin(b.values, to: &s)
            settings = s
        } else if let d = presets[name] {
            settings = Settings(json: d)
        }
        presetName = name                       // after the settings: their undo step keeps the old name
        status = "已套用預設：\(name)"
    }

    /// Returns an error text, or nil when saved.
    func savePreset(named raw: String, overwrite: Bool) -> String? {
        let name = Text.clean(raw, maxLength: 30)
        if name.isEmpty { return "請輸入名稱" }
        if Presets.builtinNames.contains(name) { return "這是內建預設的名稱，請換一個" }
        if presets[name] != nil && !overwrite { return "exists" }
        if presets[name] == nil && presets.count >= Presets.maxUser { return "最多只能儲存 \(Presets.maxUser) 個自訂預設" }
        presets[name] = settings.json
        presetName = name
        status = "已儲存預設：\(name)"
        return nil
    }

    func deletePreset(_ name: String) {
        guard presets[name] != nil else { return }
        presets[name] = nil
        presetName = Presets.placeholder
    }

    func applyLook(_ name: String) {
        guard let look = Presets.footerLooks.first(where: { $0.name == name }) else { return }
        var s = settings
        Presets.applyLook(look.values, to: &s)
        settings = s
    }

    // MARK: style (the user-designed footer)

    /// The name of the style on screen: the built-in layout, or 自訂樣式 (with the look it started from).
    var styleName: String {
        guard settings.layout == "custom" else {
            return Settings.layouts.first { $0.value == settings.layout }?.label ?? "經典三欄"
        }
        if let base = styleBase { return "自訂樣式（從「\(base)」開始）" }
        return "自訂樣式"
    }

    /// Starts a custom style from one of the one-click looks.
    func startStyle(from look: String) {
        applyLook(look)
        makeCustom()
        styleBase = look
    }

    /// The style on screen right now, in the editor's model (a built-in layout is converted).
    var effectiveStyle: FooterStyle {
        if settings.layout == "custom" { return settings.style }
        var o = FooterStyle.LayoutOptions()
        o.fields = settings.fields
        o.divider = settings.divider
        o.mirror = settings.mirror
        o.main = settings.mainLens ? "lens" : "model"
        o.logoPos = settings.logoPos
        o.centerDivider = settings.centerDivider
        o.focal = settings.exposureItems.contains("focal")
        return FooterStyle.fromLayout(settings.layout, o)
    }

    /// Switches the footer to 自訂樣式, starting from what is shown now.
    func makeCustom() {
        guard settings.layout != "custom" || !settings.footerOn else { return }
        var s = settings
        s.style = effectiveStyle
        s.layout = "custom"
        s.footerOn = true
        settings = s
    }

    func editStyle(_ change: (inout FooterStyle) -> Void) {
        var st = effectiveStyle
        change(&st)
        var s = settings
        s.style = st
        s.layout = "custom"
        s.footerOn = true
        settings = s
    }

    // MARK: looks (LUT)

    var lutNames: [String] = []

    /// Stored names of the downloaded film pack files that are present.
    var lutInstalled: Set<String> = []
    /// 0...1 while the film pack downloads.
    var lutDownload: Double?
    private var lutDownloadTask: Task<Void, Never>?

    func refreshLUTs() {
        lutNames = LUTStore.names()
        let dir = LUTStore.dir, fm = FileManager.default
        lutInstalled = Set(LUTPack.files.map { LUTPack.name(of: $0.path) }.filter { n in
            LUTLibrary.url(for: n, in: dir).map { fm.fileExists(atPath: $0.path) } ?? false
        })
    }

    /// Small previews of the selected photo through each look, by stored LUT name.
    var lutSwatches: [String: NSImage] = [:]
    private var swatchPhoto: URL?

    /// Renders the missing previews for `names` off the main thread (the selected photo's strip thumbnail, shrunk).
    func makeSwatches(_ names: [String]) async {
        guard let url = selected, let thumb = photos.first(where: { $0.url == url })?.thumb,
              let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        if swatchPhoto != url { lutSwatches = [:]; swatchPhoto = url }
        let todo = names.filter { lutSwatches[$0] == nil }
        guard !todo.isEmpty else { return }
        let made: [(String, NSImage)] = await Task.detached(priority: .utility) {
            let scale = 120 / Double(max(cg.width, cg.height))
            let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let small = ctx.makeImage() else { return [] }
            return todo.compactMap { n in
                guard let out = try? LUTStore.load(n)?.apply(to: small, intensity: 1) else { return nil }
                return (n, NSImage(cgImage: out, size: NSSize(width: w, height: h)))
            }
        }.value
        guard swatchPhoto == url else { return }
        for (n, img) in made { lutSwatches[n] = img }
    }

    /// Downloads the pinned film pack (only when asked): the missing files, or every file again with `all`.
    /// A file is written only when its bytes match the recorded SHA-256 and parse; files already there stay as they
    /// are when anything fails.
    func downloadLUTPack(all: Bool = false) {
        guard lutDownload == nil else { return }
        refreshLUTs()
        let files = all ? LUTPack.files : LUTPack.missing(installed: lutInstalled), dir = LUTStore.dir
        guard !files.isEmpty else { return }
        lutDownload = 0
        lutDownloadTask = Task {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 120
            let session = URLSession(configuration: config)
            var done = 0, failed = 0
            await withTaskGroup(of: Bool.self) { group in
                var next = 0
                func add() {
                    guard next < files.count, !Task.isCancelled else { return }
                    let f = files[next]; next += 1
                    group.addTask {
                        guard let dest = LUTLibrary.url(for: LUTPack.name(of: f.path), in: dir),
                              let (data, response) = try? await session.data(from: LUTPack.remoteURL(f.path)),
                              (response as? HTTPURLResponse)?.statusCode == 200,
                              response.expectedContentLength <= Int64(CubeLUT.maxFileBytes),
                              LUTPack.verify(data, sha256: f.sha256) else { return false }
                        do {
                            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                                    withIntermediateDirectories: true)
                            try data.write(to: dest, options: .atomic)
                            return true
                        } catch { return false }
                    }
                }
                for _ in 0..<8 { add() }
                for await ok in group {
                    done += 1
                    if !ok { failed += 1 }
                    self.lutDownload = Double(done) / Double(files.count)
                    add()
                }
            }
            session.finishTasksAndInvalidate()
            lutDownload = nil
            lutDownloadTask = nil
            refreshLUTs()
            // a cancel after the last file was saved is a finished download
            status = Task.isCancelled && done - failed < files.count ? "已取消下載底片 LUT（已下載的 \(done - failed) 個會保留）"
                : failed == 0 ? "已下載 \(files.count) 個底片 LUT"
                : "底片 LUT 有 \(failed) 個下載失敗（請檢查網路後再試一次）"
        }
    }

    /// Stops the download; the task itself clears `lutDownload` once its running requests have ended.
    func cancelLUTDownload() { lutDownloadTask?.cancel() }

    func openLUTFolder() {
        let dir = LUTStore.dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    /// Copies chosen `.cube` files into the LUT folder after checking them; never replaces a file there.
    func importLUTs() {
        let panel = NSOpenPanel()
        panel.title = "加入 LUT（.cube）"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: CubeLUT.fileExtension) ?? .data]
        guard panel.runModal() == .OK else { return }
        let urls = Array(panel.urls.prefix(200)), dir = LUTStore.dir
        Task {
            let (added, bad, existed) = await Task.detached(priority: .userInitiated) { Self.copyLUTs(urls, to: dir) }.value
            refreshLUTs()
            if settings.lutName.isEmpty, let first = added.first { settings.lutName = first }
            var parts = ["加入 \(added.count) 個 LUT"]
            if existed > 0 { parts.append("\(existed) 個同名已存在（未覆蓋）") }
            if bad > 0 { parts.append("\(bad) 個不是可用的 3D .cube") }
            status = parts.joined(separator: "，")
        }
    }

    private nonisolated static func copyLUTs(_ urls: [URL], to dir: URL) -> (added: [String], bad: Int, existed: Int) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var added: [String] = [], bad = 0, existed = 0
        for url in urls {
            // write the very bytes that were checked; .withoutOverwriting never replaces a file there
            guard let data = try? CubeLUT.read(url: url), (try? CubeLUT.parse(data)) != nil,
                  let dest = LUTLibrary.url(for: url.lastPathComponent, in: dir) else { bad += 1; continue }
            if fm.fileExists(atPath: dest.path) { existed += 1; continue }
            if (try? data.write(to: dest, options: .withoutOverwriting)) != nil { added.append(dest.lastPathComponent) } else { bad += 1 }
        }
        return (added, bad, existed)
    }

    func exportStyle() {
        let panel = NSSavePanel()
        panel.title = "匯出樣式"
        panel.nameFieldStringValue = "我的樣式.igstyle.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let payload: [String: Any] = ["format": "ig-border-style", "version": 1, "name": "",
                                      "style": effectiveStyle.json, "settings": [String: Any]()]
        do {
            try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
                .write(to: url, options: .atomic)
            status = "已匯出樣式"
        } catch {
            status = "樣式無法寫入這個位置，沒有匯出"
        }
    }

    func importStyle() {
        let panel = NSOpenPanel()
        panel.title = "匯入樣式"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // read at most one byte more than allowed, so a file that grows after a size check cannot be read whole
        guard let handle = try? FileHandle(forReadingFrom: url),
              let data = try? handle.read(upToCount: 200_001), !data.isEmpty, data.count <= 200_000,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (obj["format"] as? String) == "ig-border-style" else {
            status = "這不是樣式檔"
            return
        }
        var s = settings
        s.style = FooterStyle.sanitize(obj["style"])
        s.layout = "custom"
        s.footerOn = true
        settings = s
    }

    // MARK: preview

    /// Pixels the current zoom needs, bounded so that a zoomed render stays reasonable in memory.
    private var neededEdge: Int {
        let t = previewTarget
        return min(6000, Int(max(t.width, t.height) * zoom))
    }

    /// The preview needs more (or fewer) source pixels when the window or the zoom changes.
    private func requestPreview() {
        let need = max(1800, min(6000, neededEdge * 5 / 4))
        if let url = selected, previewSource != nil, need > previewSourceEdge || need < previewSourceEdge / 2 {
            loadPreviewSource(edge: need, url: url)
        } else {
            schedulePreview()
        }
    }

    private func loadPreviewSource() { if let url = selected { loadPreviewSource(edge: max(1800, min(6000, neededEdge * 5 / 4)), url: url) } }

    private func loadPreviewSource(edge: Int, url: URL) {
        loadTask?.cancel()                      // a smaller load that ends late must not replace this one
        if url != previewURL { previewNote = Self.loadingNote }      // an error there is about the photo before
        slowTask?.cancel()
        slowTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled { self?.previewSlow = true }
        }
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            if Task.isCancelled { return }                  // holding an arrow key: this photo is passed already
            let img = try? Renderer.loadPreview(url: url, maxEdge: edge)
            if Task.isCancelled { return }
            let info = ExifReader.read(url: url)
            guard let model = self else { return }
            await MainActor.run {
                guard !Task.isCancelled, model.selected == url else { return }
                model.slowTask?.cancel()
                model.previewSlow = false
                model.previewSource = img
                model.previewURL = url
                model.previewSourceEdge = edge
                model.previewInfo = info
                model.previewNote = img == nil ? "讀不到這張照片：檔案可能已損壞、被移走，或格式不支援" : Self.loadingNote
                model.schedulePreview()
            }
        }
    }

    func schedulePreview() {
        previewTask?.cancel()
        guard let src = previewSource else { preview = nil; return }
        let s = settings, info = previewInfo, res = resources
        let original = showOriginal
        let options = original ? s.renderOptions(lut: nil) : s.renderOptions
        let target = CGSize(width: previewTarget.width * zoom, height: previewTarget.height * zoom)
        let scale = max(1, NSScreen.main?.backingScaleFactor ?? 2)
        previewTask = Task.detached(priority: .userInitiated) { [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000)
            if Task.isCancelled { return }
            var footer: FooterSpec?
            if s.footerOn { footer = FooterSpec(options: s.footerOptions, info: info, resources: res) }
            var img: NSImage?, note = ""
            do {
                let full = try Renderer.render(src, options: options, footer: footer, resources: res)
                if Task.isCancelled { return }
                let out = Renderer.fitted(full, into: target)   // reduced once, with a good filter, to the screen pixels
                img = NSImage(cgImage: out, size: NSSize(width: Double(out.width) / scale,
                                                         height: Double(out.height) / scale))
            } catch {                                       // no picture: the one before is another photo's
                note = "無法產生這張照片的預覽：\((error as? RenderError)?.userMessage ?? "未知錯誤")"
            }
            guard let model = self else { return }
            let (shown, why) = (img, note)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                model.preview = shown
                model.previewNote = model.selected == model.previewURL ? why : Self.loadingNote
                model.previewIsOriginal = original
            }
        }
    }

    /// The footer strip for the style editor: the photo on an even border, cropped to its bottom part.
    func renderStrip() async -> NSImage? {
        guard let src = previewSource else { return nil }
        var s = settings
        s.ratio = "even"
        s.footerOn = true
        let info = previewInfo, res = resources
        return await Task.detached(priority: .userInitiated) { () -> NSImage? in
            let footer = FooterSpec(options: s.footerOptions, info: info, resources: res)
            guard let full = try? Renderer.render(src, options: s.renderOptions, footer: footer, resources: res)
            else { return nil }
            let h = full.height
            let rect = CGRect(x: 0, y: Int(Double(h) * 0.66), width: full.width, height: h - Int(Double(h) * 0.66))
            guard let strip = full.cropping(to: rect) else { return nil }
            return NSImage(cgImage: strip, size: NSSize(width: strip.width, height: strip.height))
        }.value
    }

    // MARK: export

    func chooseOutput() {
        let panel = NSOpenPanel()
        panel.title = "選擇輸出資料夾"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        outputDir = url
    }

    /// The output folder must not be, contain or lie inside a source: the listed folders and the folders the
    /// photos really are in (imported files, a folder that could not be added).
    private static func conflicts(_ items: [PhotoItem], _ folders: [URL], _ out: URL) -> Bool {
        let dirs = Set(items.map { $0.url.deletingLastPathComponent().standardizedFileURL })
        return (folders + dirs).contains { Files.conflict($0, out) }
    }

    /// Something modal is going on: adding sources or changing the selection now would change what is exported.
    var busy: Bool { stage.unfinished }
    var stage: ExportStage {
        exporting ? .exporting : planning ? .planning : overwritePrompt != nil ? .asking : .idle
    }

    /// Checks the rules, then works out in the background where each photo goes (its own earlier output, or a
    /// new name: see `ExportPlan`), asks about earlier outputs when 既有檔案 is 每次詢問, and runs.
    func export() {
        guard !exporting, !planning else { return }
        let items = photos.filter(\.checked)
        guard !items.isEmpty else { status = "沒有勾選的照片"; return }
        if outputDir == nil { chooseOutput() }
        guard let out = outputDir else { return }
        guard !Self.conflicts(items, folders, out) else {
            status = "輸出資料夾不能和來源資料夾相同或互相包含"
            AppDelegate.showIfClosed()          // the style editor, where this can also start, does not show the status
            return
        }
        // as they are now: the panel stays usable while the output folder is checked
        let policy = existingFiles, settings = self.settings, fingerprint = settings.fingerprintSource
        plan(items, out: out) { [weak self] entries, index in
            guard let self else { return }
            if policy == .ask {
                var existing = 0, different = 0, legacy = 0
                for (item, e) in zip(items, entries) where e.own {
                    existing += 1
                    if index[e.name]?.source == nil { legacy += 1 }
                    let sig = OutputSignature.make(source: item.url, settings: fingerprint)
                    if !e.complete || index[e.name]?.signature != sig { different += 1 }
                }
                if existing > 0 {
                    self.overwritePrompt = OverwritePrompt(existing: existing, different: different,
                                                           numbered: self.numberedCount(items, entries), legacy: legacy,
                                                           items: items, out: out, settings: settings)
                    AppDelegate.showIfClosed()
                    return
                }
            }
            self.run(items: items, entries: entries, out: out, policy: policy == .ask ? .skip : policy, settings: settings)
        }
    }

    /// The answer to the prompt: .overwrite, .rename or .skip, or nil to cancel. Planned again, in case the
    /// folder changed while the prompt was open.
    func resolveOverwrite(_ choice: ExistingFiles?) {
        let prompt = overwritePrompt
        overwritePrompt = nil
        if choice == nil { status = "已取消，沒有匯出任何照片" }
        guard let choice, choice != .ask, let prompt, !exporting, !planning else { return }
        let items = prompt.items, out = prompt.out
        guard !Self.conflicts(items, folders, out) else {
            status = "輸出資料夾不能和來源資料夾相同或互相包含"
            return
        }
        plan(items, out: out) { [weak self] entries, _ in
            self?.run(items: items, entries: entries, out: out, policy: choice, settings: prompt.settings)
        }
    }

    /// Scans the output folder and plans the export off the main thread (a slow disk must not stall the window),
    /// then hands the result back on it.
    private func plan(_ items: [PhotoItem], out: URL,
                      then: @escaping @MainActor ([ExportEntry], [String: OutputInfo]) -> Void) {
        planning = true
        status = "檢查輸出資料夾…"
        let urls = items.map(\.url), key = sourceKey, cache = sourceIDs
        Task.detached(priority: .userInitiated) { [weak self] in
            let index = ExportPlan.scan(out, stems: Set(urls.map(ExportPlan.stem(for:))))
            let entries = ExportPlan.plan(sources: urls, id: { cache.id(for: $0, key: key) }, index: index)
            await MainActor.run {
                guard let model = self else { return }
                model.planning = false
                model.status = ""
                then(entries, index)
            }
        }
    }

    private func numberedCount(_ items: [PhotoItem], _ entries: [ExportEntry]) -> Int {
        zip(items, entries).filter { !$1.own && $1.name != Files.outputName(for: $0.url) }.count
    }

    private func run(items: [PhotoItem], entries: [ExportEntry], out: URL, policy: ExistingFiles, settings s: Settings) {
        exporting = true
        progress = 0
        memory.startExport(of: items.map(\.url))
        for i in photos.indices { photos[i].mark = memory.mark(photos[i].url) }
        let res = resources, key = sourceKey, cache = sourceIDs
        // the LUT is read once here: replacing its file during the export changes neither the look nor the signature
        let lut = s.activeLUT, options = s.renderOptions(lut: lut), fingerprint = s.fingerprintSource(lut: lut)
        let lutMissing = lut == nil && !s.lutName.isEmpty && s.lutIntensity > 0
        let reserved = Set(entries.map { $0.name.lowercased() })
        let actions = entries.map { ExportPlan.action(for: $0, policy: policy) }
        exportTask = Task.detached(priority: .userInitiated) { [weak self] in
            var done = 0, copies = 0, numbered = 0, failed = 0, skipped = 0
            var reasons: [String: Int] = [:]
            var stopped = false
            for (n, ((item, entry), action)) in zip(zip(items, entries), actions).enumerated() {
                if Task.isCancelled { stopped = true; break }
                var mark = ExportMark.done
                if action == .skip {
                    skipped += 1; mark = .skipped
                } else {
                    do {
                        // only the finished canvas outlives this: the photo at full size need not wait for the JPEG
                        let canvas = try autoreleasepool {
                            let photo = try Renderer.load(url: item.url)
                            var footer: FooterSpec?
                            if s.footerOn {
                                footer = FooterSpec(options: s.footerOptions, info: ExifReader.read(url: item.url),
                                                    resources: res)
                            }
                            return Renderer.fitted(try Renderer.render(photo, options: options, footer: footer,
                                                                       resources: res), into: s.outputBox)
                        }
                        let sig = OutputSignature.make(source: item.url, settings: fingerprint)
                        let source = entry.source.isEmpty ? cache.id(for: item.url, key: key) : entry.source
                        let exif = s.keepExif
                            ? ExifCarry.segment(from: item.url, width: canvas.width, height: canvas.height,
                                                space: canvas.colorSpace) : nil
                        let data = try Renderer.encodeJPEG(canvas, quality: options.quality, signature: sig,
                                                           source: source, exif: exif)
                        let base = out.appendingPathComponent(Files.outputName(for: item.url))
                        switch action {
                        case .overwrite:
                            // Checked again right before: still this photo's own output (or the pre-1.2 one it
                            // was matched to)? Otherwise something else took the name meanwhile: keep it, number.
                            let dst = out.appendingPathComponent(entry.name)
                            let now = OutputSignature.read(at: dst)
                            let stillOwn = now.map { $0.source != nil ? $0.source == source : $0.signature != nil }
                                ?? !FileManager.default.fileExists(atPath: dst.path)
                            if stillOwn {
                                try Renderer.store(data, to: dst, replace: true)
                            } else {
                                _ = try Renderer.storeUnique(data, base: base, first: 2, reserved: reserved)
                                numbered += 1
                            }
                        case .copy:                          // 自動改名: a new copy next to the earlier output
                            _ = try Renderer.storeUnique(data, base: base, first: 2, reserved: reserved)
                            copies += 1
                        case .write, .skip:                  // a new output: its planned name, or the next free
                            let first = ExportPlan.family(of: entry.name)?.number ?? 1   // one if it was taken since
                            var others = reserved
                            others.remove(entry.name.lowercased())
                            let written = try Renderer.storeUnique(data, base: base, first: first, reserved: others)
                            if written.lastPathComponent != base.lastPathComponent { numbered += 1 }
                        }
                        done += 1
                    } catch RenderError.exists {
                        skipped += 1; mark = .skipped
                    } catch {
                        failed += 1; mark = .failed; reasons[(error as? RenderError)?.userMessage ?? "未知錯誤", default: 0] += 1
                    }
                }
                let p = Double(n + 1) / Double(items.count), m = mark
                guard let model = self else { return }
                await MainActor.run {
                    model.memory.setMark(m, for: item.url)
                    if let i = model.photos.firstIndex(where: { $0.url == item.url }) { model.photos[i].mark = m }
                    model.progress = p
                    model.status = "匯出中 \(n + 1) / \(items.count)"
                }
            }
            let (d, c, nb, sk, f, halted) = (done, copies, numbered, skipped, failed, stopped)
            let why = reasons.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "、")
            guard let model = self else { return }
            await MainActor.run {
                model.exporting = false
                var notes: [String] = []
                if c > 0 { notes.append("\(c) 張自動改名") }
                if lutMissing { notes.append("找不到 LUT，沒有套用底片風格") }
                if nb > 0 { notes.append("\(nb) 張因已有同名檔案而加上編號") }
                model.lastExportDir = d > 0 ? out : nil
                model.status = (halted ? "已停止，已完成 \(d) 張、未處理 \(items.count - d - sk - f) 張" : "完成 \(d) 張") + (notes.isEmpty ? "" : "（" + notes.joined(separator: "，") + "）")
                    + (sk > 0 ? "，略過 \(sk) 張（已存在）" : "")
                    + (f > 0 ? "，失敗 \(f) 張（\(why)）" : "")
                model.exportedCounts = [:]              // out of date now; the source manager counts again
                model.importedExported = nil
                AppDelegate.showIfClosed()
            }
        }
    }

    func stopExport() { exportTask?.cancel() }

    /// Stops after the photo being written, and returns once that one is finished: no half file is left behind.
    func finishExport() async {
        stopExport()
        await exportTask?.value
    }
}

/// Source IDs by path, size and modification time: reading the metadata of thousands of photos again each time
/// the source manager opens would be slow on an external disk. A changed file gets a new entry.
final class SourceIDCache: @unchecked Sendable {
    private var ids: [String: String] = [:]
    private let lock = NSLock()

    func id(for url: URL, key: Data) -> String {
        var st = stat()
        let stamp = stat(url.path, &st) == 0
            ? "\(st.st_size)|\(st.st_mtimespec.tv_sec)|\(st.st_mtimespec.tv_nsec)" : "?"
        let k = url.standardizedFileURL.path + "|" + stamp
        lock.lock()
        if let hit = ids[k] { lock.unlock(); return hit }
        lock.unlock()
        let id = OutputSignature.sourceID(for: url, key: key)
        lock.lock()
        if ids.count > 50_000 { ids.removeAll() }
        ids[k] = id
        lock.unlock()
        return id
    }
}
