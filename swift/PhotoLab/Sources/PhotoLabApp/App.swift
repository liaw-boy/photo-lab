import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)       // a plain executable (swift run) is not a "regular" app by itself
        NSApp.activate(ignoringOtherApps: true)
        if let icon = NSImage(contentsOf: AppPaths.iconURL()) {
            NSApp.applicationIconImage = icon           // the same icon as the Python version
        }
        _ = Updater.shared                              // starts the daily update check (packaged app only)
    }

    static weak var model: AppModel?

    /// Closing the window does not cut an export short; the Dock icon brings the window back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        Self.model?.stage.unfinished != true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, model.stage.unfinished else { return .terminateNow }
        let alert = NSAlert()
        // the export goes on behind the question: these words stay true at every stage of it
        alert.messageText = "要結束 Photo_Lab 嗎？"
        alert.informativeText = "還沒開始的照片不會匯出；已完成的檔案會保留。"
        alert.addButton(withTitle: "先不結束")
        alert.addButton(withTitle: "結束").hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        guard model.exporting else { return .terminateNow }      // it may have finished behind the question
        finishThenQuit(model)
        return .terminateLater
    }

    /// Quits once the photo being written is finished. A disk that no longer answers must not keep the app open:
    /// after 20 seconds it quits anyway (a timer, because it also fires while the main queue is held up).
    private func finishThenQuit(_ model: AppModel) {
        var replied = false
        let quit = {
            if !replied { replied = true; NSApp.reply(toApplicationShouldTerminate: true) }
        }
        let limit = Timer(timeInterval: 20, repeats: false) { _ in quit() }
        RunLoop.main.add(limit, forMode: .common)
        Task { @MainActor in
            await model.finishExport()
            quit()
        }
    }
}

@main
struct PhotoLabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    /// `PhotoLab [--output DIR] [--demo-footer] <folder or photos...>`: opens them (existing paths only).
    private func openLaunchArguments() {
        var args = Array(CommandLine.arguments.dropFirst())
        var urls: [URL] = []
        while !args.isEmpty {
            let a = args.removeFirst()
            if a == "--demo-footer" { model.settings.footerOn = true }
            else if a == "--output", !args.isEmpty {
                model.outputDir = URL(fileURLWithPath: args.removeFirst(), isDirectory: true)
            } else if !a.hasPrefix("-"), FileManager.default.fileExists(atPath: a) {
                urls.append(URL(fileURLWithPath: a))
            }
        }
        if !urls.isEmpty { model.add(urls: urls) } else { model.reloadPhotos() }
        model.refreshCounts()
    }

    /// Light by default (also on a dark system); 外觀 menu: 淺色 / 深色 / 跟隨系統.
    private var scheme: ColorScheme? {
        switch model.appearance {
        case "dark": return .dark
        case "system": return nil
        default: return .light
        }
    }

    /// The text field's own undo, through the responder chain.
    private func textAction(_ name: String) { NSApp.sendAction(Selector((name)), to: nil, from: nil) }

    var body: some Scene {
        WindowGroup("Photo_Lab") {
            ContentView(model: model)
                .respectReduceMotion()
                .preferredColorScheme(scheme)
                .onAppear {
                    guard AppDelegate.model == nil else { return }     // the window came back from the Dock
                    AppDelegate.model = model
                    openLaunchArguments()
                }
        }
        .defaultSize(width: 1380, height: 880)
        .commands {
            CommandGroup(after: .appInfo) {
                if Updater.shared.isAvailable {
                    Button("檢查更新…") { Updater.shared.checkForUpdates() }
                        .disabled(!Updater.shared.canCheck)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("加入資料夾…") { model.chooseFolder() }.keyboardShortcut("o").disabled(model.busy)
                Button("匯入照片…") { model.choosePhotos() }.keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.busy)
                Divider()
                Button("匯出勾選的照片") { model.export() }.keyboardShortcut("e")
                    .disabled(model.busy || model.checkedCount == 0)
                Button("停止匯出") { model.stopExport() }.keyboardShortcut(".").disabled(!model.exporting)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("復原") { model.namingPreset ? textAction("undo:") : model.undo() }
                    .keyboardShortcut("z").disabled(!model.canUndo && !model.namingPreset)
                Button("重做") { model.namingPreset ? textAction("redo:") : model.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo && !model.namingPreset)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button(model.allChecked ? "取消勾選全部照片" : "勾選全部照片") { model.toggleAll() }
                    .keyboardShortcut("a", modifiers: [.command, .option]).disabled(model.photos.isEmpty || model.busy)
            }
            CommandGroup(after: .toolbar) {
                Button("放大") { model.zoom = min(AppModel.zoomRange.upperBound, model.zoom * 1.25) }
                    .keyboardShortcut("=")
                Button("縮小") { model.zoom = max(AppModel.zoomRange.lowerBound, model.zoom / 1.25) }
                    .keyboardShortcut("-")
                Button("適合視窗") { model.zoom = 1 }.keyboardShortcut("0")
                Divider()
            }
            CommandMenu("外觀") {
                Picker("外觀", selection: $model.appearance) {
                    Text("淺色").tag("light")
                    Text("深色").tag("dark")
                    Text("跟隨系統").tag("system")
                }
                .pickerStyle(.inline)
            }
            CommandGroup(replacing: .help) {
                Button("自備品牌 logo 與字體…") { LogoHelp.show() }
            }
        }

        Window("樣式編輯器", id: "style-editor") {
            StyleEditorView(model: model)
                .respectReduceMotion()
                .preferredColorScheme(scheme)
        }
        .defaultSize(width: 1180, height: 700)
    }
}

/// Brand logos and fonts are not shipped (trademarks / licences): this tells where to put them and opens the folder.
@MainActor
enum LogoHelp {
    private static func folder(_ name: String) -> URL {
        let fm = FileManager.default
        let res = AppPaths.resources()
        let wanted = name == "logos" ? res.logosDir : res.fontsDir
        // never point into the app bundle itself: use the user's Application Support folder there
        if wanted.path.hasPrefix(Bundle.main.bundleURL.path + "/") {
            return fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Photo_Lab").appendingPathComponent(name)
        }
        return wanted
    }

    static func show() {
        let logos = folder("logos"), fonts = folder("fonts")
        let alert = NSAlert()
        alert.messageText = "自備品牌 logo 與字體"
        alert.informativeText = """
        品牌 logo 與字體因商標與授權不內含，請放進下面的資料夾：

        logo：\(logos.path)
        字體：\(fonts.path)

        logo 要求：
        • PNG、背景透明、深色 logo（5 MB 以下）
        • 檔名用小寫品牌名，例如 canon.png、sony.png、nikon.png、fujifilm.png、omsystem.png
        • 模糊背景可另放淺色版：sony_dark.png

        放好後切換一下樣式或重新開啟，頁尾就會出現 logo；沒有檔案的品牌顯示成純文字。
        字體可放 .ttf / .otf / .ttc，之後在「進階 → 字體」選用。
        """
        alert.addButton(withTitle: "打開 logo 資料夾")
        alert.addButton(withTitle: "打開字體資料夾")
        alert.addButton(withTitle: "關閉")
        switch alert.runModal() {
        case .alertFirstButtonReturn: openFolder(logos)
        case .alertSecondButtonReturn: openFolder(fonts)
        default: break
        }
    }

    /// Creates the folder when missing and shows it in Finder; never opens something that is not a folder.
    private static func openFolder(_ url: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.open(url)
    }
}
