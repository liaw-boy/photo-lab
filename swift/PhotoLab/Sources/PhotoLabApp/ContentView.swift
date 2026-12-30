import PhotoLabCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var advancedOpen = false
    @State private var showSources = false
    @State private var showLUTHelp = false
    @AppStorage("panel.lutMode") private var lutMode = false
    @AppStorage("panel.outputOpen") private var outputOpen = false
    @State private var lutCategory: String?          // nil = category list; "mine" = imported files
    @AppStorage("panel.lutByBrand") private var lutByBrand = false
    @State private var lutSub: String?               // second-level group inside lutCategory
    @State private var showSavePreset = false
    @State private var showDeletePreset = false
    @State private var showReplacePreset = false
    @State private var presetNameInput = ""
    @State private var presetError: String?
    @GestureState private var pinch = 1.0   // resets by itself when a pinch is cancelled (menus, panels)
    @State private var dragStart: Double?
    @State private var dropTargeted = false
    @FocusState private var stripFocused: Bool
    @FocusState private var filmsFocused: Bool
    @State private var filmShown: String?       // the row ↑ ↓ moved to, to scroll it into view

    // In pieces (body > presetDialogs > window > settingsColumn): as one expression it is too long for the type
    // checker of the older Swift that CI uses.
    private var settingsColumn: some View {
        ScrollViewReader { proxy in
            ScrollView { settingsPanel.padding(.horizontal, Paper.gap + 2).padding(.vertical, Paper.gap) }
                .defaultScrollAnchor(.top)
                .onChange(of: filmShown) { _, row in if let row { proxy.scrollTo(row) } }
        }
        .frame(width: 340)
        .background(Paper.bg)
    }

    private var dropHint: some View {
        RoundedRectangle(cornerRadius: Paper.radius)
            .strokeBorder(Paper.ink, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
            .background(Paper.ink.opacity(0.06))
            .overlay(Text("放開以加入資料夾或照片").font(.system(size: 18, weight: .bold))
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Paper.surface, in: Capsule())
                .overlay(Capsule().stroke(Paper.ink, lineWidth: Paper.line)))
            .padding(6)
            .allowsHitTesting(false)
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            previewArea
            splitter
            actionBar
            thumbStrip
        }
        .background(Paper.bg)
    }

    private var window: some View {
        HStack(spacing: 0) {
            settingsColumn
            mainColumn
        }
        .frame(minWidth: 1100, minHeight: 700)
        .toggleStyle(PaperCheckboxStyle())
        .onChange(of: showSavePreset) { _, open in model.namingPreset = open }
        .onChange(of: dialogOpen) { _, open in model.dialogOpen = open }
        // A window closed with a dialog open: the style editor may still be there, and its undo must work.
        .onAppear { model.namingPreset = showSavePreset; model.dialogOpen = dialogOpen }
        .onDisappear { model.namingPreset = false; model.dialogOpen = false }
        .sheet(isPresented: $showSources) { SourceManagerView(model: model).respectReduceMotion() }
        .dropDestination(for: URL.self) { urls, _ in dropped(urls) } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted { dropHint }
        }
        .animation(Paper.quick, value: dropTargeted)
    }

    private func dropped(_ urls: [URL]) -> Bool {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty, !model.busy, !dialogOpen else { return false }
        model.add(urls: files)
        return true
    }

    private var presetDialogs: some View {
        window
        .paperDialog("儲存預設", isPresented: $showSavePreset, message: "把目前的邊框與相機資訊設定存成一組預設。",
                     field: ("預設名稱（最多 30 字）", $presetNameInput), buttons: [
            DialogButton(label: "取消", role: .cancel),
            DialogButton(label: "儲存", role: .primary) {
                let r = model.savePreset(named: presetNameInput, overwrite: false)
                if r == "exists" { showReplacePreset = true } else if let r { presetError = r }
            },
        ])
        .paperDialog("覆蓋預設？", isPresented: $showReplacePreset,
                     message: "已有名為「\(presetNameInput)」的預設，要用目前的設定取代它嗎？", buttons: [
            DialogButton(label: "取消", role: .cancel),
            DialogButton(label: "覆蓋", role: .primary) { _ = model.savePreset(named: presetNameInput, overwrite: true) },
        ])
    }

    var body: some View {
        presetDialogs
        .paperDialog("哪裡可以找到 LUT？", isPresented: $showLUTHelp, message: """
            Photo_Lab 不內含任何 LUT，請使用你有權使用的 .cube 檔（3D、33 或 64 格常見）。

            免費來源範例：GitHub 上的 YahiaAngelo/Film-Luts（Pat David 底片模擬，CC BY-SA 4.0，轉成 .cube）。\
            使用或分享成品時請依各 LUT 的授權標示作者。

            注意：給相機或 Log 影片用的 LUT（例如 Magic Lantern、Cineon Log）套在一般照片上顏色會不對，請選「sRGB／Rec.709 輸入」的版本。
            """, buttons: [
            DialogButton(label: "打開 LUT 資料夾") { model.openLUTFolder() },
            DialogButton(label: "好", role: .primary),
        ])
        .paperDialog("刪除預設？", isPresented: $showDeletePreset,
                     message: "「\(model.presetName)」會被刪除，這個動作無法復原。", buttons: [
            DialogButton(label: "取消", role: .cancel),
            DialogButton(label: "刪除", role: .destructive) { model.deletePreset(model.presetName) },
        ])
        .paperDialog("啟動提醒", isPresented: Binding(get: { model.startupWarning != nil },
                                                    set: { if !$0 { model.startupWarning = nil } }),
                     message: model.startupWarning ?? "", buttons: [DialogButton(label: "好", role: .primary)])
        .paperDialog("無法儲存", isPresented: Binding(get: { presetError != nil }, set: { if !$0 { presetError = nil } }),
                     message: presetError ?? "", buttons: [DialogButton(label: "好", role: .primary) {
                         if model.presets.count < Presets.maxUser { showSavePreset = true }     // the typed name is still there
                     }])
        .paperDialog("輸出檔已存在", isPresented: Binding(get: { model.overwritePrompt != nil },
                                                      set: { if !$0 && model.overwritePrompt != nil { model.resolveOverwrite(nil) } }),
                     message: model.overwritePrompt.map(overwriteMessage) ?? "",
                     buttons: overwriteButtons)
    }

    /// Same settings as last time: 略過 is the answer Return gives; different settings: 自動改名 (keeps both).
    private var overwriteButtons: [DialogButton] {
        let same = (model.overwritePrompt?.different ?? 0) == 0
        return [
            DialogButton(label: "取消", role: .cancel) { model.resolveOverwrite(nil) },
            DialogButton(label: "覆蓋", role: .destructive) { model.resolveOverwrite(.overwrite) },
            DialogButton(label: "自動改名", role: same ? .normal : .primary) { model.resolveOverwrite(.rename) },
            DialogButton(label: "略過（只匯出新的）", role: same ? .primary : .normal) { model.resolveOverwrite(.skip) },
        ]
    }

    private func overwriteMessage(_ p: OverwritePrompt) -> String {
        var t = "有 \(p.existing) 張照片已經匯出到這個資料夾過。"
        t += p.different > 0 ? "其中 \(p.different) 張當時的設定和現在不同，或沒有寫完。" : "當時的設定和現在相同。"
        if p.numbered > 0 { t += "\n另有 \(p.numbered) 張的檔名已被其他檔案使用，會存成 -2、-3…（不會蓋掉它們）。" }
        if p.legacy > 0 { t += "\n其中 \(p.legacy) 張是 1.2 以前的輸出，只能依檔名判斷是否為同一張照片。" }
        return t + "\n\n自動改名會另存成 -2、-3…，舊檔保留；覆蓋會換掉舊檔。"
    }

    // MARK: left panel

    private var layoutUsesFields: Bool { ["classic3", "center1", "center2", "split"].contains(model.settings.layout) }
    /// The one-click look that matches the current layout (nil for 自訂樣式).
    private var activeLook: String? {
        switch model.settings.layout {
        case "classic3": return "經典"
        case "center1": return "簡約置中"
        case "center2": return "完整資訊"
        case "split": return "左右分開"
        case "logo": return "只放 logo"
        case "custom":
            let hero = FooterStyle.sanitize(Presets.heroStyle)
            return FooterStyle.sanitize(model.settings.style.json) == hero ? "logo 機型" : nil
        default: return nil
        }
    }
    private var usesExposure: Bool { model.settings.layout != "logo" }

    private var settingsPanel: some View {
        VStack(spacing: Paper.gap) {
            HStack(spacing: 10) {
                if let icon = model.headerIcon {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 26))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Photo_Lab").font(.system(size: 20, weight: .bold))
                    Text(AppPaths.version.isEmpty ? "" : "版本 \(AppPaths.version)").font(.system(size: 11)).foregroundStyle(Paper.muted)
                }
                Spacer()
                if Updater.shared.isAvailable {
                    let newVersion = Updater.shared.newVersion
                    Button(newVersion.map { "有新版本 \($0)" } ?? "檢查更新") { Updater.shared.checkForUpdates() }
                        .buttonStyle(PaperButtonStyle(filled: newVersion != nil, compact: true))
                        .disabled(!Updater.shared.canCheck)
                        .help(newVersion == nil ? "到 GitHub 檢查是否有新版本" : "按下查看更新內容並安裝")
                }
            }
            .padding(.bottom, 0)
            presetCard
            PaperSegmented(options: [("邊框與資訊", false), ("底片風格", true)], selection: $lutMode)
            Group {
                if lutMode {
                    lutPanel
                } else {
                    frameCard
                    footerCard
                }
            }
            .transition(Paper.swap)
            outputCard
        }
        .animation(Paper.smooth, value: panelState)
    }

    /// What decides which controls the panel shows; a slider or a look changes none of it.
    private var panelState: [String] {
        ["\(lutMode)", "\(model.settings.footerOn)", "\(model.settings.rounded)", lutCategory ?? "", lutSub ?? "",
         "\(model.settings.lutName.isEmpty)", "\(model.lutDownload != nil)"]
    }

    private var presetCard: some View {
        PaperCard(title: "預設組合", symbol: "square.grid.2x2") {
            HStack(spacing: 6) {
                PaperDropdown(entries: presetEntries, accessibility: "預設組合") {
                    Text(model.presetName).lineLimit(1)
                }
                Button("儲存") { presetNameInput = ""; showSavePreset = true }
                    .buttonStyle(PaperButtonStyle(compact: true))
                Button("刪除") { showDeletePreset = true }
                    .buttonStyle(PaperButtonStyle(compact: true))
                    .disabled(model.presets[model.presetName] == nil)
            }
        }
    }

    private var presetEntries: [MenuEntry] {
        var e: [MenuEntry] = [.header("內建")]
        e += Presets.builtinNames.map { n in .item(n, checked: model.presetName == n) { model.applyPreset(n) } }
        if !model.presets.isEmpty {
            e.append(.header("我的預設"))
            e += model.presets.keys.sorted().map { n in .item(n, checked: model.presetName == n) { model.applyPreset(n) } }
        }
        e.append(.divider)
        e.append(.item("重設為只加白邊（可復原）") { model.reset() })
        return e
    }

    private var sourceEntries: [MenuEntry] {
        var e: [MenuEntry] = [.item("全部照片", checked: model.view == .all) { model.view = .all }]
        e += model.folders.map { f in .item(f.lastPathComponent, checked: model.view == .folder(f)) { model.view = .folder(f) } }
        if !model.imported.isEmpty { e.append(.item("已匯入", checked: model.view == .imported) { model.view = .imported }) }
        if !model.busy {                        // as in the 檔案 menu: no new sources during an export
            e += [.divider, .item("加入資料夾…  ⌘O") { model.chooseFolder() },
                  .item("匯入照片…  ⇧⌘O") { model.choosePhotos() }, .item("管理來源…") { showSources = true }]
        }
        return e
    }

    /// Set once, rarely touched: folded to a one-line summary unless opened.
    private var outputCard: some View {
        PaperCard(title: "匯出設定", symbol: "square.and.arrow.up") {
            Button { withAnimation(Paper.smooth) { outputOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(outputSummary).lineLimit(1).truncationMode(.middle).foregroundStyle(Paper.muted)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(Paper.mark)
                        .rotationEffect(.degrees(outputOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).font(.system(size: 12))
            .accessibilityLabel(outputOpen ? "收起匯出設定" : "展開匯出設定")
            if outputOpen { outputControls }
        }
    }

    private var outputSummary: String {
        let width = model.settings.outputWidth == 0 ? "原尺寸" : "寬 \(model.settings.outputWidth) px"
        return [model.outputDir?.lastPathComponent ?? "尚未選擇資料夾", width, "品質 \(model.settings.outputQuality)"]
            .joined(separator: "・")
    }

    @ViewBuilder private var outputControls: some View {
            HStack {
                Text("輸出到").font(.system(size: 12))
                Text(model.outputDir?.lastPathComponent ?? "尚未選擇").lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(model.outputDir == nil ? Paper.muted : Paper.ink)
                    .help(model.outputDir?.path ?? "")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).frame(height: Paper.controlHeight)
                    .background(Paper.fill, in: RoundedRectangle(cornerRadius: Paper.controlRadius))
                Button("選擇") { model.chooseOutput() }.buttonStyle(PaperButtonStyle())
                    .disabled(model.exporting || model.planning)
            }
            HStack {
                Text("既有檔案").font(.system(size: 12))
                PaperDropdown(entries: ExistingFiles.allCases.map { e in
                    .item(e.label, checked: model.existingFiles == e) { model.existingFiles = e }
                }, compact: false, accessibility: "既有檔案") {
                    Text(model.existingFiles.label).lineLimit(1)
                }
                .disabled(model.exporting || model.planning)
                .help("照片在輸出資料夾已有上次的輸出時怎麼做。1.2 起的輸出記得自己的來源照片：別張照片的同名檔案不會被覆蓋，新的輸出改用 -2、-3…（1.2 以前的輸出只能依檔名判斷）")
            }
            PaperMenu(title: "尺寸", options: Settings.outputWidths, selection: Binding(
                get: { String(model.settings.outputWidth) }, set: { model.settings.outputWidth = Int($0) ?? 0 }))
                .help("縮小到這個寬度（不會放大）；Instagram 以 1080 px 寬顯示，較大的檔案會被重新壓縮")
            PaperMenu(title: "品質", options: Settings.outputQualities, selection: Binding(
                get: { String(model.settings.outputQuality) }, set: { model.settings.outputQuality = Int($0) ?? 95 }))
                .help("JPEG 品質；數字越小檔案越小")
            Toggle("保留拍攝資訊（不含位置與序號）", isOn: $model.settings.keepExif)
                .toggleStyle(PaperSwitchStyle())
                .help("把相機、鏡頭、光圈、快門、ISO、拍攝時間寫進輸出檔；GPS 位置、機身序號、擁有者名稱一律不寫。拍攝時間含時區，公開分享時請留意")
    }

    private var frameCard: some View {
        PaperCard(title: "邊框", symbol: "square.dashed") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(Settings.ratios, id: \.value) { r in
                    RatioTile(label: r.label, value: r.value, selected: model.settings.ratio == r.value) {
                        model.settings.ratio = r.value
                    }
                }
            }
            HStack {
                Text("粗細")
                Spacer()
                Text("\(Int(model.settings.thickness))").monospacedDigit()
                    .frame(width: 40, height: 24).background(Paper.fill, in: RoundedRectangle(cornerRadius: 8))
            }
            PaperSlider(value: whole(\.thickness), range: 0...50, label: "邊框粗細")
            PaperSegmented(options: [("白底", false), ("模糊", true)], selection: $model.settings.blurBackground)
            Toggle("圓角", isOn: $model.settings.rounded).toggleStyle(PaperSwitchStyle())
            if model.settings.rounded {
                HStack {
                    Text("弧度").font(.system(size: 12))
                    PaperSlider(value: whole(\.cornerPerMille), range: 1...60, label: "圓角弧度")
                    Text("\(Int(model.settings.cornerPerMille))").monospacedDigit().frame(width: 28)
                }
            }
        }
    }

    /// A paper dialog is up: keys must not reach the controls behind it.
    private var dialogOpen: Bool {
        showSavePreset || showReplacePreset || showDeletePreset || showLUTHelp || presetError != nil
            || model.startupWarning != nil || model.overwritePrompt != nil
    }

    // MARK: film looks (LUT mode)

    private var lutPanel: some View {
        VStack(spacing: Paper.gap) {
            lutCurrentCard
            if model.lutInstalled.count < LUTPack.files.count || model.lutDownload != nil { lutDownloadCard }
            PaperCard(title: lutCategoryTitle, symbol: "camera.filters") {
                if let id = lutCategory {
                    Button { if lutSub != nil { lutSub = nil } else { lutCategory = nil } } label: {
                        Label(lutSub != nil ? "返回\(lutGroups.first { $0.id == id }?.title ?? "")" : "返回分類",
                              systemImage: "chevron.left")
                    }
                    .buttonStyle(.plain).foregroundStyle(Paper.muted).font(.system(size: 12))
                    if id == "mine" { lutMineList.transition(Paper.swap) } else if let c = lutGroups.first(where: { $0.id == id }) {
                        let subs = LUTPack.subgroups(of: c, installed: model.lutInstalled)
                        if subs.count > 1, lutSub == nil {
                            lutSubList(subs).transition(Paper.swap)
                        } else {
                            let shown = subs.first { $0.id == lutSub } ?? c
                            lutFilmList(shown).transition(Paper.swap)
                        }
                    }
                } else {
                    lutCategoryList.transition(Paper.swap)
                }
            }
            .task(id: "\(swatchNames)|\(model.selected?.path ?? "")|\(model.photos.first { $0.url == model.selected }?.thumb != nil)") {
                await model.makeSwatches(swatchNames)
            }
            if model.lutInstalled.count == LUTPack.files.count, model.lutDownload == nil {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LUTPack.credit).font(.system(size: 11)).foregroundStyle(Paper.muted)
                    Button("重新下載底片 LUT") { model.downloadLUTPack(all: true) }
                        .buttonStyle(.plain).font(.system(size: 11)).underline().foregroundStyle(Paper.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
        .onAppear { model.refreshLUTs() }
    }

    private var lutCategoryTitle: String {
        guard let id = lutCategory else { return "分類" }
        let top = id == "mine" ? "我的 LUT" : lutGroups.first { $0.id == id }?.title ?? "分類"
        guard let sub = lutSub, let c = lutGroups.first(where: { $0.id == id }),
              let s = LUTPack.subgroups(of: c, installed: model.lutInstalled).first(where: { $0.id == sub }) else { return top }
        return top + "・" + s.title
    }

    private func lutSubList(_ subs: [LUTPack.Category]) -> some View {
        VStack(spacing: 6) {
            ForEach(subs) { c in
                let n = LUTPack.films(in: c, installed: model.lutInstalled).count
                lutRow(c.title, detail: "\(n) 款", on: c.contains(String(model.settings.lutName.dropFirst(LUTPack.root.count + 1))),
                       swatch: cover(c).flatMap { model.lutSwatches[$0] }, opens: true) {
                    lutSub = c.id
                }
            }
        }
    }

    /// The look shown as a group's preview.
    private func cover(_ c: LUTPack.Category) -> String? {
        LUTPack.cover(of: c, installed: model.lutInstalled).map { standard($0).name }
    }

    /// Looks whose previews the card on screen needs.
    private var swatchNames: [String] {
        guard let id = lutCategory else { return lutGroups.compactMap(cover) + model.lutNames.prefix(1) }
        if id == "mine" { return model.lutNames }
        guard let c = lutGroups.first(where: { $0.id == id }) else { return [] }
        let subs = LUTPack.subgroups(of: c, installed: model.lutInstalled)
        if subs.count > 1, lutSub == nil { return subs.compactMap(cover) }
        return LUTPack.films(in: subs.first { $0.id == lutSub } ?? c, installed: model.lutInstalled).map { standard($0).name }
    }

    private var lutGroups: [LUTPack.Category] { lutByBrand ? LUTPack.brands : LUTPack.categories }

    private var lutCurrentCard: some View {
        PaperCard(title: "目前套用", symbol: "checkmark.circle") {
            HStack {
                Text(lutDisplayName(model.settings.lutName)).font(.system(size: 14, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                if !model.settings.lutName.isEmpty {
                    Button("移除") { model.settings.lutName = "" }.buttonStyle(PaperButtonStyle(compact: true))
                }
            }
            if !model.settings.lutName.isEmpty {
                if LUTStore.load(model.settings.lutName) == nil {
                    Text("找不到或無法讀取這個 LUT，匯出時不會套用").font(.system(size: 12)).foregroundStyle(Paper.alert)
                }
                HStack {
                    Text("強度").font(.system(size: 12))
                    PaperSlider(value: Binding(get: { model.settings.lutIntensity },
                                               set: { model.settings.lutIntensity = ($0 * 20).rounded() / 20 }),
                                range: 0...1, step: 0.05, label: "LUT 強度",
                                valueText: "\(Int((model.settings.lutIntensity * 100).rounded()))%")
                    Text("\(Int((model.settings.lutIntensity * 100).rounded()))%").monospacedDigit()
                        .font(.system(size: 12)).frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    private var lutDownloadCard: some View {
        PaperCard(title: "免費底片 LUT", symbol: "arrow.down.circle") {
            let have = model.lutInstalled.count, all = LUTPack.files.count
            if model.lutDownload == nil {
                Text(have > 0 ? "已有 \(have) 個，還缺 \(all - have) 個。繼續下載只會抓缺少的檔案。"
                     : "約 280 個底片模擬（負片、正片、黑白、拍立得、Fuji 機身），約 37 MB。按下才會連網下載，每個檔案都會核對內容。")
                    .font(.system(size: 12)).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let p = model.lutDownload {
                ProgressView(value: p).tint(Paper.ink)
                HStack {
                    Text("下載中 \(Int(p * 100))%").font(.system(size: 12)).monospacedDigit()
                    Spacer()
                    Button("取消") { model.cancelLUTDownload() }.buttonStyle(PaperButtonStyle(compact: true))
                        .accessibilityLabel("取消下載底片 LUT")
                }
            } else {
                Button(have > 0 ? "繼續下載" : "下載底片 LUT") { model.downloadLUTPack() }.buttonStyle(PaperButtonStyle(filled: true))
            }
            Text(LUTPack.credit).font(.system(size: 11)).foregroundStyle(Paper.muted)
        }
    }

    private var lutCategoryList: some View {
        VStack(spacing: 6) {
            PaperSegmented(options: [("類型", false), ("品牌", true)], selection: $lutByBrand)
            ForEach(lutGroups) { c in
                let n = LUTPack.films(in: c, installed: model.lutInstalled).count
                lutRow(c.title, detail: n == 0 ? "未下載" : "\(n) 款", on: lutCategory(of: model.settings.lutName) == c.id,
                       swatch: cover(c).flatMap { model.lutSwatches[$0] }, opens: true) {
                    lutCategory = c.id; lutSub = nil
                }
                .disabled(n == 0)
            }
            lutRow("我的 LUT", detail: model.lutNames.isEmpty ? "加入 .cube" : "\(model.lutNames.count) 個",
                   on: !model.settings.lutName.isEmpty && lutCategory(of: model.settings.lutName) == nil,
                   swatch: model.lutNames.first.flatMap { model.lutSwatches[$0] }, opens: true) {
                lutCategory = "mine"
            }
        }
    }

    private func lutFilmList(_ c: LUTPack.Category) -> some View {
        let films = LUTPack.films(in: c, installed: model.lutInstalled)
        return VStack(spacing: 6) {
            ForEach(films) { film in
                let current = film.variants.contains { $0.name == model.settings.lutName }
                lutRow(film.title, detail: film.variants.count > 1 ? "\(film.variants.count) 種" : "", on: current,
                       swatch: model.lutSwatches[standard(film).name]) {
                    if !current { model.settings.lutName = standard(film).name }
                    filmShown = nil
                    filmsFocused = true
                }
                .id(standard(film).name)
                if current && film.variants.count > 1 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 4)], spacing: 4) {
                        ForEach(film.variants, id: \.name) { v in
                            Button(v.label) { model.settings.lutName = v.name }
                                .buttonStyle(PaperButtonStyle(filled: v.name == model.settings.lutName, compact: true))
                                .accessibilityAddTraits(v.name == model.settings.lutName ? .isSelected : [])
                                .help("曝光／色溫變化：− 較暗、+ 較亮，冷／暖為色調")
                        }
                    }
                    .padding(.leading, 12)
                }
            }
        }
        .modifier(arrowKeys(films.map { standard($0).name },
                            at: films.firstIndex { $0.variants.contains { $0.name == model.settings.lutName } }))
    }

    /// ↑ ↓ pick the previous / next look of the list, once one was clicked.
    private func arrowKeys(_ names: [String], at current: Int?) -> some ViewModifier {
        ArrowKeys(focus: $filmsFocused, photos: PhotoKeys(model: model, blocked: dialogOpen)) { d in
            guard !dialogOpen, !names.isEmpty else { return false }
            let next = current.map { min(names.count - 1, max(0, $0 + d)) } ?? (d > 0 ? 0 : names.count - 1)
            if next != current { model.settings.lutName = names[next]; filmShown = names[next] }
            return true
        }
    }

    private func standard(_ film: LUTPack.Film) -> LUTPack.Variant {
        film.variants.first { $0.label == "標準" } ?? film.variants[0]
    }

    private var lutMineList: some View {
        VStack(spacing: 6) {
            ForEach(model.lutNames, id: \.self) { n in
                lutRow((n as NSString).deletingPathExtension, detail: "", on: model.settings.lutName == n,
                       swatch: model.lutSwatches[n]) {
                    model.settings.lutName = n
                    filmShown = nil
                    filmsFocused = true
                }
                .id(n)
            }
            HStack(spacing: 6) {
                Button("加入…") { model.importLUTs() }.buttonStyle(PaperButtonStyle(compact: true))
                    .help("選擇 .cube 檔，複製到 LUT 資料夾")
                Button("打開資料夾") { model.openLUTFolder() }.buttonStyle(PaperButtonStyle(compact: true))
                Spacer()
                Button("哪裡找？") { showLUTHelp = true }.buttonStyle(.plain).underline()
                    .font(.system(size: 12)).foregroundStyle(Paper.muted)
            }
        }
        .modifier(arrowKeys(model.lutNames, at: model.lutNames.firstIndex(of: model.settings.lutName)))
    }

    private func lutRow(_ title: String, detail: String, on: Bool, swatch: NSImage? = nil, opens: Bool = false,
                        action: @escaping () -> Void) -> some View {
        let keyed = on && !opens && filmsFocused        // where ↑ ↓ start from
        return Button(action: action) {
            HStack(spacing: 8) {
                if !opens {
                    Image(systemName: on ? "largecircle.fill.circle" : "circle").font(Paper.glyph)
                        .foregroundStyle(on ? Paper.ink : Paper.muted)
                }
                if let swatch {
                    Image(nsImage: swatch).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 44, height: 30).clipShape(RoundedRectangle(cornerRadius: 4))
                }
                Text(title).fontWeight(on ? .semibold : .regular).lineLimit(1)
                Spacer()
                Text(detail).font(.system(size: 12)).foregroundStyle(Paper.muted)
                if opens { Image(systemName: "chevron.right").font(Paper.mark).foregroundStyle(Paper.muted) }
            }
            .padding(.horizontal, 10).frame(height: swatch == nil ? 30 : 40)
            .contentShape(Rectangle())
            .background(on ? Paper.ink.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: Paper.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius)
                .stroke(Paper.ink.opacity(keyed ? 1 : 0.2), lineWidth: keyed ? Paper.line : 0.5))
            .modifier(PaperHover(active: !on))
            .animation(Paper.quick, value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The pack category a stored name belongs to; nil for an imported file or none.
    private func lutCategory(of name: String) -> String? {
        let parts = name.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == LUTPack.root else { return nil }
        return lutGroups.first { $0.contains(parts[1]) }?.id
    }

    private func lutDisplayName(_ name: String) -> String {
        if name.isEmpty { return "無" }
        if let film = LUTPack.film(containing: name, installed: model.lutInstalled),
           let v = film.variants.first(where: { $0.name == name }) {
            return v.label == "標準" ? film.title : "\(film.title) · \(v.label)"
        }
        return ((name as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    private var footerCard: some View {
        PaperCard(title: "相機資訊", symbol: "camera") {
            Toggle("在底部顯示相機參數", isOn: $model.settings.footerOn).toggleStyle(PaperSwitchStyle())
            if model.settings.footerOn {
                if model.preview != nil, model.previewInfo == PhotoInfo() { NoCameraInfoNote() }
                FlowLayout(spacing: 6) {
                    ForEach(Presets.footerLooks, id: \.name) { look in
                        Button(look.name) { model.applyLook(look.name) }
                            .buttonStyle(PaperButtonStyle(filled: activeLook == look.name, compact: true))
                            .accessibilityAddTraits(activeLook == look.name ? .isSelected : [])
                    }
                }
                Button { openWindow(id: "style-editor") } label: {
                    Label("編輯樣式…", systemImage: "pencil").frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(filled: activeLook == nil, compact: true))
                fieldToggles.disabled(!layoutUsesFields)
                if !layoutUsesFields {
                    Text(model.settings.layout == "logo" ? "這個樣式只有 logo，沒有欄位可選" : "這個樣式的欄位請按「編輯樣式…」調整")
                        .font(.system(size: 11)).foregroundStyle(Paper.muted)
                }
                PaperTextField(placeholder: "自訂文字（例如地點）", text: $model.settings.customText)
                PaperMenu(title: "日期格式", options: Settings.dateFormats, selection: $model.settings.dateFormat)
                    .disabled(model.settings.layout == "logo")
                VStack(alignment: .leading, spacing: 8) {
                    Button { withAnimation(Paper.smooth) { advancedOpen.toggle() } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right").font(Paper.mark)
                                .rotationEffect(.degrees(advancedOpen ? 90 : 0))
                            Text(advancedOpen ? "進階" : "進階（字體、顏色、大小…）")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())      // the whole row is the hit area, not only the arrow
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(advancedOpen ? "已展開" : "已收合")
                    if advancedOpen { advancedControls }
                }
            }
        }
    }

    private var advancedControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            PaperMenu(title: "字體", options: model.fonts.map { (label: $0.label, value: $0.key) },
                      selection: $model.settings.font)
            HStack {
                PaperMenu(title: "文字顏色", options: Settings.colors, selection: $model.settings.colorChoice)
                if model.settings.colorChoice == "custom" {
                    ColorPicker("", selection: Binding(
                        get: { Color(hex: model.settings.customColor) },
                        set: { model.settings.customColor = $0.hexString }), supportsOpacity: false)
                        .labelsHidden()
                }
            }
            scaleSlider("文字大小", \.textScale, 0.5...2.0)
            scaleSlider("logo 大小", \.logoScale, 0.4...2.5)
            scaleSlider("資訊列高度", \.heightScale, 0.6...2.5)
            if usesExposure {
                PaperMenu(title: "順序", options: Settings.exposureOrders, selection: $model.settings.exposureOrder)
            }
            Button("重設進階選項") {
                var s = model.settings
                s.font = "auto"; s.colorChoice = "auto"; s.textScale = 1; s.logoScale = 1; s.heightScale = 1
                s.exposureItems = ["aperture", "shutter", "iso"]; s.exposureOrder = "std"
                model.settings = s
            }
            .buttonStyle(PaperButtonStyle(compact: true))
        }
    }

    private func scaleSlider(_ title: String, _ key: WritableKeyPath<Settings, Double>,
                             _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).frame(width: 78, alignment: .leading)
            PaperSlider(value: Binding(get: { model.settings[keyPath: key] },
                                       set: { model.settings[keyPath: key] = ($0 * 20).rounded() / 20 }),
                        range: range, step: 0.05, label: title,
                        valueText: "\(Int((model.settings[keyPath: key] * 100).rounded()))%")
            Text("\(Int((model.settings[keyPath: key] * 100).rounded()))%").monospacedDigit()
                .font(.system(size: 12)).frame(width: 44, alignment: .trailing)
        }
    }

    /// A slider value that snaps to whole numbers without drawing a tick mark for every step.
    private func whole(_ key: WritableKeyPath<Settings, Double>) -> Binding<Double> {
        Binding(get: { model.settings[keyPath: key] }, set: { model.settings[keyPath: key] = $0.rounded() })
    }

    /// 機型 / 鏡頭 / 焦距 / 參數 / 日期. 焦距 and 參數 are the two halves of the exposure text.
    private var fieldToggles: some View {
        func plain(_ key: String, _ label: String) -> some View {
            Toggle(label, isOn: Binding(
                get: { model.settings.fields.contains(key) },
                set: { on in
                    if on { model.settings.fields.insert(key) } else { model.settings.fields.remove(key) }
                }))
        }
        let triple = ["aperture", "shutter", "iso"]
        let focal = Binding<Bool>(
            get: { model.settings.fields.contains("exposure") && model.settings.exposureItems.contains("focal") },
            set: { on in
                var s = model.settings
                s.exposureItems.removeAll { $0 == "focal" }
                if on { s.exposureItems.append("focal"); s.fields.insert("exposure") }
                if s.exposureItems.isEmpty { s.fields.remove("exposure") }
                model.settings = s
            })
        let params = Binding<Bool>(
            get: { model.settings.fields.contains("exposure") && model.settings.exposureItems.contains { triple.contains($0) } },
            set: { on in
                var s = model.settings
                s.exposureItems.removeAll { triple.contains($0) }
                if on { s.exposureItems += triple; s.fields.insert("exposure") }
                if s.exposureItems.isEmpty { s.fields.remove("exposure") }
                model.settings = s
            })
        return HStack {
            plain("camera", "機型")
            plain("lens", "鏡頭")
            Toggle("焦距", isOn: focal)
            Toggle("參數", isOn: params)
            plain("date", "日期")
        }
        .toggleStyle(PaperCheckboxStyle())
    }

    // MARK: preview

    private var previewArea: some View {
        VStack(spacing: 6) {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: Paper.radius).fill(Paper.canvas)
                if let img = model.preview {
                    previewPhoto(img, in: geo.size)
                } else {
                    emptyPreview
                }
            }
            .overlay(alignment: .top) {
                if model.previewSlow, model.preview != nil {
                    readingNote
                }
            }
            .animation(Paper.quick, value: model.previewSlow)
            .onAppear { updateTarget(geo.size) }
            .onChange(of: geo.size) { _, new in updateTarget(new) }
        }
            previewBar      // below the photo, not over it: a floating bar hid the footer being checked
        }
        .padding(.horizontal, Paper.gap + 2)
        .padding(.top, Paper.gap)
        .padding(.bottom, Paper.inner)
    }

    private func previewPhoto(_ img: NSImage, in size: CGSize) -> some View {
        ScrollView([.horizontal, .vertical], showsIndicators: model.zoom > 1.01) {
            ZStack {
                Image(nsImage: img).interpolation(.high).antialiased(true)
                    .id(model.previewIsOriginal).transition(.opacity)
            }
            .animation(Paper.quick, value: model.previewIsOriginal)
            .frame(minWidth: size.width - 4, minHeight: size.height - 4)
            .scaleEffect(pinch)
        }
        .defaultScrollAnchor(.center)
        .gesture(MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { v in
                model.zoom = min(AppModel.zoomRange.upperBound,
                                 max(AppModel.zoomRange.lowerBound, model.zoom * v.magnification))
            })
        .onTapGesture(count: 2) { model.zoom = model.zoom > 1.01 ? 1 : 2.5 }
        .clipShape(RoundedRectangle(cornerRadius: Paper.radius))
    }

    @ViewBuilder private var emptyPreview: some View {
        let empty = model.photos.isEmpty && model.previewNote != AppModel.loadingNote
        VStack(spacing: 14) {
            if empty {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).accessibilityHidden(true)
            }
            Text(model.previewNote).multilineTextAlignment(.center)
            if empty {
                HStack(spacing: Paper.inner) {
                    Button("加入資料夾…") { model.chooseFolder() }.buttonStyle(PaperButtonStyle(filled: true)).help("⌘O")
                    Button("匯入照片…") { model.choosePhotos() }.buttonStyle(PaperButtonStyle()).help("⇧⌘O")
                }
                .disabled(model.busy)
            }
        }
        .foregroundStyle(Paper.ink).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var readingNote: some View {
        Text("讀取照片中…").font(.system(size: 12, weight: .semibold)).foregroundStyle(Paper.ink)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Paper.surface, in: Capsule())
            .overlay(Capsule().stroke(Paper.ink, lineWidth: Paper.line))
            .padding(10).transition(.opacity).allowsHitTesting(false)
    }

    private var previewBar: some View {
        HStack {
            undoButtons
            Text(model.selected?.lastPathComponent ?? "").font(.system(size: 12)).foregroundStyle(Paper.muted)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            if model.preview != nil, model.settings.lutIntensity > 0, LUTStore.load(model.settings.lutName) != nil {
                originalButton
            }
            zoomBar.fixedSize().opacity(model.preview == nil ? 0 : 1).disabled(model.preview == nil)
        }
    }

    @ViewBuilder private var undoButtons: some View {
        Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 14) }
            .buttonStyle(PaperButtonStyle(compact: true)).accessibilityLabel("復原").help("復原設定（⌘Z）")
            .disabled(!model.canUndo)
        Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 14) }
            .buttonStyle(PaperButtonStyle(compact: true)).accessibilityLabel("重做").help("重做（⇧⌘Z）")
            .disabled(!model.canRedo)
    }

    /// Press and hold, as in most photo editors: release to go back to the look.
    private var originalButton: some View {
        Label("按住看原圖", systemImage: "square.split.2x1")
            .font(.system(size: 12)).padding(.horizontal, 10).frame(height: 26)
            .foregroundStyle(model.showOriginal ? Paper.surface : Paper.ink)
            .background(model.showOriginal ? Paper.ink : Paper.surface,
                        in: RoundedRectangle(cornerRadius: Paper.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius).stroke(Paper.ink, lineWidth: Paper.thin))
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 50,
                                pressing: { model.showOriginal = $0 }, perform: {})
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(model.showOriginal ? "顯示原圖" : "顯示底片效果")
            .accessibilityAction { model.showOriginal.toggle() }
            .onDisappear { model.showOriginal = false }   // a press cut short must not leave the look off
            .help("按住滑鼠（或在照片列按住 \\ 鍵）比較套用底片前的樣子")
    }

    private var zoomBar: some View {
        HStack(spacing: 8) {
            Button { model.zoom = max(1, model.zoom / 1.25) } label: { Image(systemName: "minus").frame(width: 14) }
                .buttonStyle(PaperButtonStyle(compact: true)).accessibilityLabel("縮小").help("縮小（⌘−）")
                .disabled(model.zoom <= 1)
            PaperSlider(value: Binding(get: { log2(model.zoom) },
                                       set: { model.zoom = min(6, max(1, pow(2, $0))) }),
                        range: 0...log2(6), step: 0.25, label: "縮放",
                        valueText: "\(Int((model.zoom * 100).rounded()))%")
                .frame(width: 90)
            Button { model.zoom = min(6, model.zoom * 1.25) } label: { Image(systemName: "plus").frame(width: 14) }
                .buttonStyle(PaperButtonStyle(compact: true)).accessibilityLabel("放大").help("放大（⌘＋）")
                .disabled(model.zoom >= 6)
            Text("\(Int((model.zoom * 100).rounded()))%").font(.system(size: 12)).monospacedDigit().frame(width: 44)
            Button("適合視窗") { model.zoom = 1 }.buttonStyle(PaperButtonStyle(compact: true)).help("適合視窗（⌘0）")
                .disabled(model.zoom <= 1)
        }
    }

    /// The preview is rendered to exactly the pixels it occupies on screen, so it is not resampled again.
    private func updateTarget(_ size: CGSize) {
        let scale = max(1, NSScreen.main?.backingScaleFactor ?? 2)
        let w = max(200, size.width - 8) * scale, h = max(200, size.height - 8) * scale
        model.previewTarget = CGSize(width: w.rounded(), height: h.rounded())
    }

    // MARK: actions + strip

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            actionButtons
            // a row of its own: next to the buttons there was no room for the result of an export
            HStack(spacing: Paper.gap) {
                Text(model.photos.isEmpty ? "" : "\(model.photos.count) 張，已勾選 \(model.checkedCount) 張")
                    .font(.system(size: 13, weight: .bold)).lineLimit(1).fixedSize()
                Text(model.status).font(.system(size: 12)).lineLimit(1).truncationMode(.middle).help(model.status)
                Spacer(minLength: 0)
            }
            .frame(height: 18)
        }
        .padding(.horizontal, Paper.gap + 2)
        .padding(.bottom, 2)
    }

    private var actionButtons: some View {
        HStack(spacing: Paper.inner) {
            PaperDropdown(entries: sourceEntries, accessibility: "來源") {
                Text(model.folders.isEmpty && model.imported.isEmpty ? "還沒有來源，按這裡加入" : model.viewLabel)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 200, alignment: .leading)
            }
            .fixedSize()
            Spacer()
            if !model.exporting, model.photos.contains(where: { $0.mark == .failed }) {
                Button("看失敗的照片") { model.selectNextFailed() }.buttonStyle(PaperButtonStyle(compact: true))
                    .help("跳到下一張匯出失敗的照片")
            }
            if let dir = model.lastExportDir, !model.exporting {
                Button { model.reveal(dir) } label: { Label("在 Finder 顯示", systemImage: "folder") }
                    .buttonStyle(PaperButtonStyle(compact: true))
            }
            if model.exporting {
                Capsule().fill(Paper.fill).frame(width: 120, height: 6)
                    .overlay(alignment: .leading) { Capsule().fill(Paper.ink).frame(width: 120 * model.progress, height: 6)
                        .animation(Paper.smooth, value: model.progress) }
                    .overlay(Capsule().stroke(Paper.ink.opacity(0.6), lineWidth: Paper.thin))
                    .accessibilityElement().accessibilityLabel("匯出進度")
                    .accessibilityValue("\(Int(model.progress * 100))%")
                Button("停止") { model.stopExport() }.buttonStyle(PaperButtonStyle(compact: true))
            }
            Button(model.allChecked ? "取消全選" : "全選") { model.toggleAll() }
                .buttonStyle(PaperButtonStyle(compact: true)).disabled(model.photos.isEmpty || model.busy)
            Button { model.export() } label: { Label(model.checkedCount == 0 ? "匯出勾選的照片" : "匯出 \(model.checkedCount) 張", systemImage: "square.and.arrow.up") }
                .buttonStyle(PaperButtonStyle(filled: true))
                .help(model.outputDir.map { "匯出到 \($0.path)（⌘E）" } ?? "匯出勾選的照片；會先請你選輸出資料夾（⌘E）")
                .disabled(model.exporting || model.planning || model.checkedCount == 0)
        }
        .animation(Paper.quick, value: model.exporting)
    }

    /// Drag this bar up / down to resize the strip; the thumbnails scale with it (56...180 pt high, remembered).
    private var splitter: some View {
        Color.clear
            .frame(height: 14)
            // a full-width rule with the grip on it: reads as the border between viewer and strip
            .overlay(Rectangle().fill(Paper.ink.opacity(0.15)).frame(height: 1).padding(.horizontal, Paper.gap + 2))
            .overlay(Capsule().fill(Paper.ink.opacity(0.35)).frame(width: 44, height: 5)
                .padding(.horizontal, 6).background(Paper.bg))
            .accessibilityElement()
            .accessibilityLabel("縮圖列高度")
            .accessibilityValue("\(Int(model.thumbHeight))")
            .accessibilityAdjustableAction { d in
                let h = model.thumbHeight + (d == .increment ? 10 : -10)
                model.thumbHeight = min(AppModel.thumbRange.upperBound, max(AppModel.thumbRange.lowerBound, h))
            }
            .contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { v in
                    if dragStart == nil { dragStart = model.thumbHeight }
                    let h = (dragStart ?? model.thumbHeight) - v.translation.height
                    model.thumbHeight = min(AppModel.thumbRange.upperBound, max(AppModel.thumbRange.lowerBound, h.rounded()))
                }
                .onEnded { _ in dragStart = nil })
    }

    private var thumbStrip: some View {
        let h = model.thumbHeight
        return ScrollViewReader { proxy in ScrollView(.horizontal) {
            LazyHStack(spacing: Paper.inner) {
                let dups = model.duplicateNames
                ForEach($model.photos) { $item in
                    ThumbTile(item: $item, isSelected: model.selected == item.url, focused: stripFocused, height: h,
                              folderHint: dups.contains(item.name) ? item.url.deletingLastPathComponent().lastPathComponent : nil) {
                        model.selected = item.url
                        stripFocused = true
                    }
                    .contextMenu {
                        Button("在 Finder 顯示") { model.reveal(item.url) }
                        Button(item.checked ? "取消勾選" : "勾選") { item.checked.toggle() }
                        Button("只勾選這張") { model.checkOnly(item.url) }
                    }
                    .id(item.url)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .onChange(of: model.selected) { _, u in            // keep the picked photo in view (← → walk off screen)
            guard let u else { return }
            withAnimation(Paper.quick) { proxy.scrollTo(u) }
        }
        .onAppear { if let u = model.selected { proxy.scrollTo(u) } }       // the window came back
        }
        .frame(height: h + 12 + 20 + 6)                          // picture + ring room + file name + a little air
        .focusable()
        .focusEffectDisabled()
        .focused($stripFocused)
        .modifier(PhotoKeys(model: model, blocked: dialogOpen))
        .padding(.horizontal, Paper.gap + 2)
        .padding(.bottom, Paper.inner)
    }
}

/// Why the footer of the photo on screen stays empty.
struct NoCameraInfoNote: View {
    var body: some View {
        Text("這張照片沒有相機資訊（截圖或編輯過的檔案常會這樣），底部只會顯示自訂文字")
            .font(.system(size: 12)).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// Keys for the photo on screen: ← → previous / next, space ticks, hold \ for the original (as in Lightroom).
private struct PhotoKeys: ViewModifier {
    let model: AppModel
    let blocked: Bool

    func body(content: Content) -> some View {
        content
            .onKeyPress(.leftArrow) { guard !blocked else { return .ignored }; model.selectStep(-1); return .handled }
            .onKeyPress(.rightArrow) { guard !blocked else { return .ignored }; model.selectStep(1); return .handled }
            .onKeyPress(.space) { guard !blocked, !model.busy else { return .ignored }; model.toggleSelectedChecked(); return .handled }
            .onKeyPress(keys: ["\\"], phases: [.down, .up]) { press in
                guard !blocked, model.settings.lutIntensity > 0, !model.settings.lutName.isEmpty else { return .ignored }
                model.showOriginal = press.phase == .down
                return .handled
            }
    }
}

/// A list that takes ↑ ↓ while it has the focus; the photo keys keep working there.
private struct ArrowKeys: ViewModifier {
    let focus: FocusState<Bool>.Binding
    let photos: PhotoKeys
    let step: (Int) -> Bool

    func body(content: Content) -> some View {
        content.focusable().focusEffectDisabled().focused(focus)
            .onKeyPress(.upArrow) { step(-1) ? .handled : .ignored }
            .onKeyPress(.downArrow) { step(1) ? .handled : .ignored }
            .modifier(photos)
    }
}

struct ThumbTile: View {
    @Binding var item: PhotoItem
    let isSelected: Bool
    let focused: Bool
    let height: CGFloat
    var folderHint: String?
    let select: () -> Void
    private var width: CGFloat { (height * 1.5).rounded() }

    var body: some View {
        VStack(spacing: 2) {
            thumbnail
                .padding(6)                                    // room for the selection ring around the picture
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Paper.ink, lineWidth: focused ? 3 : 2)
                        .opacity(isSelected ? 1 : 0)
                        .animation(Paper.quick, value: isSelected)
                )
            Text(folderHint.map { "\($0)/\(item.name)" } ?? item.name)
                .font(.system(size: 11)).lineLimit(1).truncationMode(.head).frame(width: width)
                .help(item.url.path)
        }
        .contentShape(Rectangle())
        .modifier(PaperHover(active: !isSelected, radius: 12))
        .onTapGesture(perform: select)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.name + (item.checked ? "，已勾選" : "") + (item.unreadable ? "，讀不到" : "") + (markText.isEmpty ? "" : "，\(markText)"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
        .accessibilityAction(named: item.checked ? "取消勾選" : "勾選") { item.checked.toggle() }
    }

    private var thumbnail: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let t = item.thumb { Image(nsImage: t).resizable().scaledToFill() }
                else if item.unreadable {
                    VStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 16))
                        Text("讀不到").font(.system(size: 11))
                    }
                    .foregroundStyle(Paper.ink).frame(maxWidth: .infinity, maxHeight: .infinity).background(Paper.fill)
                }
                else { Rectangle().fill(Paper.fill) }
            }
            .frame(width: width, height: height)
            .background(Paper.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Paper.ink.opacity(0.35), lineWidth: 1))
            Toggle(isOn: $item.checked) { EmptyView() }.toggleStyle(PaperCheckboxStyle()).accessibilityLabel("勾選").padding(6)
        }
        .overlay(alignment: .bottomTrailing) {
            if item.mark != .none {
                Text(markText).font(.system(size: 10, weight: .bold)).foregroundStyle(Paper.onInk)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Paper.ink, in: Capsule())
                    .padding(6)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(Paper.quick, value: item.mark)
    }

    private var markText: String {
        switch item.mark {
        case .done: return "完成"
        case .failed: return "失敗"
        case .skipped: return "略過"
        case .none: return ""
        }
    }
}
