import PhotoLabCore
import SwiftUI

let tokenLabels: [(token: String, label: String)] = [
    ("logo", "品牌 logo"), ("model", "機型"), ("model_auto", "機型（自動）"), ("brand_model", "品牌＋機型"),
    ("brand", "品牌"), ("lens", "鏡頭"), ("focal", "焦距"), ("aperture", "光圈"), ("shutter", "快門"),
    ("iso", "ISO"), ("exposure", "拍攝參數"), ("date", "日期時間"), ("custom", "自訂文字"),
]

private let tokenSymbols: [String: String] = [
    "logo": "seal", "brand": "seal", "model": "camera", "model_auto": "camera", "brand_model": "camera",
    "lens": "circle.circle", "focal": "scope", "aperture": "camera.aperture", "shutter": "timer", "iso": "sun.max",
    "exposure": "slider.horizontal.3", "date": "calendar", "custom": "text.alignleft",
]

private let toneChoices: [(label: String, value: String)] = [("深墨", "strong"), ("中灰", "normal"), ("淺灰", "weak")]
private let blockTitles = ["left": "左側區塊", "center": "中間區塊", "right": "右側區塊"]
private let alignChoices: [(label: String, value: String)] = [("靠左", "left"), ("置中", "center"), ("靠右", "right")]

/// Design the footer: three blocks of two lines. Click a line, then click the elements it should show; one set of
/// controls below applies to that line. Dragging works too, for the order and for moving between lines.
struct StyleEditorView: View {
    @Bindable var model: AppModel
    @State private var selection: ChipID?
    @State private var strip: NSImage?

    private struct StripKey: Equatable { let settings: Settings; let photo: URL? }
    struct ChipID: Equatable { let block: String; let line: Int; let index: Int }
    private struct Slot: Equatable { var block: String; var line: Int }
    @State private var dropTarget: ChipID?
    @State private var trayTargeted = false
    @State private var slot = Slot(block: "left", line: 0)      // the line the panel below edits
    @State private var endTarget: String?       // "block:line" while a drag hovers the end of that line

    private var style: FooterStyle { model.effectiveStyle }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Paper.gap + 4) {
                header
                previewStrip
                if strip != nil, model.previewInfo == PhotoInfo() { NoCameraInfoNote() }
                HStack(alignment: .top, spacing: Paper.gap) {
                    ForEach(Self.blockNames, id: \.self) { name in blockCard(name) }
                }
                .fixedSize(horizontal: false, vertical: true)       // all three as tall as the tallest
                panel
            }
            .padding(16)
        }
        .font(.system(size: 13))
        .toggleStyle(PaperCheckboxStyle())
        .frame(minWidth: 1020, minHeight: 600)
        .background(Paper.bg)
        // the window would start with the custom text selected, where one stray key replaces it
        .onAppear { DispatchQueue.main.async { NSApp.windows.first { $0.title == "樣式編輯器" }?.makeFirstResponder(nil) } }
        .task(id: StripKey(settings: model.settings, photo: model.previewURL)) {     // the photo that is loaded, not the picked one
            try? await Task.sleep(nanoseconds: 60_000_000)
            if Task.isCancelled { return }
            let new = await model.renderStrip()
            if !Task.isCancelled { strip = new }
        }
    }

    // MARK: header + preview

    private var header: some View {
        HStack(spacing: Paper.inner) {
            Text("資訊列樣式").font(.system(size: 18, weight: .bold))
            Text("先點一行，再點要顯示的項目")
                .font(.system(size: 12)).foregroundStyle(Paper.muted)
            Spacer()
            PaperDropdown(entries: [.header("從現成樣式開始（會取代目前的設定）")]
                          + Presets.footerLooks.map { look in .item(look.name) { model.startStyle(from: look.name) } },
                          accessibility: "樣式") {
                HStack(spacing: 6) {
                    Text("樣式：").foregroundStyle(Paper.muted)
                    Text(model.styleName).fontWeight(.semibold)
                }
            }
            .fixedSize()
            .help("目前使用的樣式。選單可以改從現成的樣式開始")
            Toggle("右側加分隔線", isOn: Binding(
                get: { style.divider },
                set: { on in model.editStyle { $0.divider = on } }))
            Button("匯入…") { model.importStyle() }.buttonStyle(PaperButtonStyle(compact: true))
            Button("匯出…") { model.exportStyle() }.buttonStyle(PaperButtonStyle(compact: true))
        }
    }

    private static let trayTokens: [(token: String, label: String)] = [
        ("logo", "品牌 logo"), ("model_auto", "機型"), ("lens", "鏡頭"), ("focal", "焦距"), ("exposure", "拍攝參數"),
        ("date", "日期"), ("custom", "自訂文字"),
    ]

    private func line(_ s: Slot) -> StyleLine {
        let lines = style.block(s.block).lines
        return lines.indices.contains(s.line) ? lines[s.line] : StyleLine(items: [])
    }

    /// Everything about the chosen line: what it shows and how it looks. A placed chip dropped here is removed.
    private var panel: some View {
        let ln = line(slot)
        return VStack(alignment: .leading, spacing: Paper.gap) {
            Text("\(blockTitles[slot.block] ?? "") · 第 \(slot.line + 1) 行").font(.system(size: 14, weight: .bold))
            FlowLayout(spacing: Paper.inner) {
                ForEach(Self.trayTokens, id: \.token) { t in trayItem(t.token, t.label, on: ln.items.contains(t.token)) }
                if ln.items.contains("custom") {
                    PaperTextField(placeholder: "輸入自訂文字，例如地點", text: $model.settings.customText).frame(width: 220)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !ln.items.isEmpty { lineControls(ln) }
        }
        .padding(Paper.pad)
        .background(Paper.fill.opacity(trayTargeted ? 1 : 0.6), in: RoundedRectangle(cornerRadius: Paper.radius))
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first else { return false }
            return removeChip(raw)
        } isTargeted: { trayTargeted = $0 }
    }

    private func trayItem(_ token: String, _ label: String, on: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: on ? "checkmark" : tokenSymbols[token] ?? "text.alignleft").font(Paper.glyph).frame(width: 14)
            Text(label)
        }
        .foregroundStyle(on ? Paper.onInk : Paper.ink)
        .padding(.horizontal, 10).frame(height: Paper.controlHeight)
        .background(on ? Paper.ink : Paper.surface, in: RoundedRectangle(cornerRadius: Paper.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius).stroke(Paper.ink, lineWidth: Paper.thin))
        .modifier(PaperHover(active: !on))
        .contentShape(Rectangle())
        .onTapGesture { toggle(token) }
        .focusable(interactions: .activate)         // Tab and space, when keyboard navigation is on
        .onKeyPress(keys: [.space, .return]) { _ in toggle(token); return .handled }
        .draggable("photolab-token:\(token)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { toggle(token) }
        .help(on ? "點一下從這一行拿掉" : "點一下加到這一行")
    }

    private func toggle(_ token: String) {
        if !edit({ $0.toggleItem(token, block: slot.block, line: slot.line) }) { NSSound.beep() }      // the line is full
    }

    private func lineControls(_ ln: StyleLine) -> some View {
        let (block, li) = (slot.block, slot.line)
        let blk = style.block(block)
        return FlowLayout(spacing: Paper.gap) {
            HStack(spacing: 4) {
                Text("字級")
                sizeButton(block, li, ln, -5, "minus", "縮小")
                Text("\(ln.size)%").monospacedDigit().frame(width: 40)
                sizeButton(block, li, ln, 5, "plus", "放大")
            }
            .frame(height: Paper.controlHeight)
            HStack(spacing: 6) {
                Text("顏色")
                PaperSegmented(options: toneChoices, selection: Binding(get: { ln.color },
                    set: { v in model.editStyle { $0.modify(block) { $0.lines[li].color = v } } })).frame(width: 170)
            }
            .frame(height: Paper.controlHeight)
            Toggle("粗體", isOn: Binding(get: { ln.bold },
                set: { v in model.editStyle { $0.modify(block) { $0.lines[li].bold = v } } }))
            .fixedSize().frame(height: Paper.controlHeight)
            if ln.items.count > 1 {
                Toggle("項目間加線", isOn: Binding(get: { ln.sep == "divider" },
                    set: { v in model.editStyle { $0.modify(block) { $0.lines[li].sep = v ? "divider" : "gap" } } }))
                .fixedSize().frame(height: Paper.controlHeight)
            }
            if blk.lines.count == 2, blk.lines.allSatisfy({ !$0.items.isEmpty }) {     // one line has nothing to align to
                HStack(spacing: 6) {
                    Text("兩行對齊")
                    PaperSegmented(options: alignChoices, selection: Binding(get: { blk.align },
                        set: { v in model.editStyle { $0.modify(block) { $0.align = v } } })).frame(width: 170)
                }
                .frame(height: Paper.controlHeight)
                Button("兩行對調") { _ = edit { $0.swapLines(block) } }
                    .buttonStyle(PaperButtonStyle(compact: true)).fixedSize().frame(height: Paper.controlHeight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var previewStrip: some View {
        ZStack {
            Rectangle().fill(Paper.fill)
            if let img = strip {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit().padding(.horizontal, Paper.pad)
            } else {
                Text("加入照片後這裡會顯示效果").foregroundStyle(Paper.muted)
            }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: Paper.radius))
        .overlay(RoundedRectangle(cornerRadius: Paper.radius).stroke(Paper.ink, lineWidth: Paper.line))
    }

    // MARK: blocks

    private func blockCard(_ name: String) -> some View {
        let blk = style.block(name)
        return VStack(alignment: .leading, spacing: Paper.inner) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {     // the handle: drag it onto another block to swap the two
                    Image(systemName: "line.3.horizontal").font(Paper.glyph).foregroundStyle(Paper.muted)
                    Text(blockTitles[name] ?? name).font(.system(size: 14, weight: .bold)).fixedSize()
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .draggable("photolab-block:\(name)")
                .help("拖到另一個區塊上，兩個區塊的內容會對調")
            }
            .frame(height: 24)

            if blk.logo == "left" && !blk.lines.contains(where: { $0.items.contains("logo") }) {      // set by the built-in looks: the logo stands left of the whole text block
                HStack(spacing: 6) {
                    Image(systemName: "seal").font(Paper.glyph)
                    Text("品牌 logo（整塊文字左側）")
                    Button { model.editStyle { $0.modify(name) { $0.logo = "none" } } } label: {
                        chipIcon("xmark")
                    }
                    .buttonStyle(.plain).foregroundStyle(Paper.muted).accessibilityLabel("移除 logo")
                    .help("移除；要放回去，點一行再點「品牌 logo」")
                }
                .padding(.horizontal, 10).frame(height: Paper.compactHeight)
                .background(Paper.surface, in: RoundedRectangle(cornerRadius: Paper.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius).stroke(Paper.ink, lineWidth: Paper.thin))
            }
            ForEach(0..<FooterStyle.maxLines, id: \.self) { i in lineSlot(Slot(block: name, line: i)) }
            Spacer(minLength: 0)
        }
        .padding(Paper.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Paper.surface, in: RoundedRectangle(cornerRadius: Paper.radius))
        .overlay(RoundedRectangle(cornerRadius: Paper.radius).stroke(Paper.ink, lineWidth: Paper.thin))
        .dropDestination(for: String.self) { items, _ in      // anywhere on the card, also when it has no line yet
            guard let raw = items.first else { return false }
            return dropOnBlock(raw, block: name)
        }
    }

    /// A drop on the card itself: goes to the first line with room.
    private func dropOnBlock(_ raw: String, block: String) -> Bool {
        let free = (0..<FooterStyle.maxLines).first { line(Slot(block: block, line: $0)).items.count < FooterStyle.maxItems }
        return dropChip(raw, block: block, line: free ?? 0, index: nil)
    }

    private func lineSlot(_ s: Slot) -> some View {
        let items = line(s).items, on = slot == s
        return FlowLayout(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { ii, token in
                chip(s.block, s.line, ii, token, count: items.count)
            }
            if !items.isEmpty { endSlot(s.block, s.line) }
        }
        .frame(maxWidth: .infinity, minHeight: Paper.compactHeight, alignment: .leading)
        .overlay(alignment: .leading) {
            if items.isEmpty {
                Text("第 \(s.line + 1) 行（空）").font(.system(size: 12)).foregroundStyle(Paper.muted).allowsHitTesting(false)
            }
        }
        .padding(8)
        .background {       // a button behind the chips: a tap gesture on the whole slot does not get mouse clicks
            Button { slot = s; selection = nil } label: {
                RoundedRectangle(cornerRadius: Paper.controlRadius).fill(on ? Paper.fill : Paper.surface)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHidden(true)
        }
        .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius)
            .strokeBorder(on ? Paper.ink : Paper.muted.opacity(0.6),
                          style: StrokeStyle(lineWidth: on ? 2 : 1, dash: items.isEmpty && !on ? [4, 3] : []))
            .allowsHitTesting(false))
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first else { return false }
            return dropChip(raw, block: s.block, line: s.line, index: nil)
        } isTargeted: { on in
            let key = "\(s.block):\(s.line)"
            if on { endTarget = key } else if endTarget == key { endTarget = nil }
        }
        .animation(Paper.quick, value: on)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(blockTitles[s.block] ?? "")第 \(s.line + 1) 行")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { slot = s; selection = nil }
    }

    private func sizeButton(_ block: String, _ li: Int, _ ln: StyleLine, _ step: Int, _ symbol: String,
                            _ label: String) -> some View {
        Button { model.editStyle { _ = $0.resizeLine(block, line: li, by: step) } } label: {
            Image(systemName: symbol).font(Paper.mark).frame(width: 10, height: 12)
        }
        .buttonStyle(PaperButtonStyle(compact: true))
        .disabled(ln.size == (step < 0 ? FooterStyle.sizeRange.lowerBound : FooterStyle.sizeRange.upperBound))
        .help("這一行的字\(label) 5%").accessibilityLabel("字級\(label)，目前 \(ln.size)%")
    }

    /// The whole height of the chip takes the click, not only the small drawing.
    private func chipIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(Paper.mark).frame(width: 16, height: Paper.compactHeight).contentShape(Rectangle())
    }

    private func chip(_ block: String, _ li: Int, _ ii: Int, _ token: String, count: Int) -> some View {
        let id = ChipID(block: block, line: li, index: ii)
        let selected = selection == id
        return HStack(spacing: 6) {
            if selected && ii > 0 {
                Button { move(block, li, ii, -1) } label: { chipIcon("chevron.left") }.buttonStyle(.plain).accessibilityLabel("往前移").help("往前移")
            }
            Image(systemName: tokenSymbols[token] ?? "text.alignleft").font(Paper.glyph).frame(width: 14)
            Text((Self.trayTokens + tokenLabels).first { $0.token == token }?.label ?? token)
            if selected && ii < count - 1 {
                Button { move(block, li, ii, 1) } label: { chipIcon("chevron.right") }.buttonStyle(.plain).accessibilityLabel("往後移").help("往後移")
            }
            Button {
                model.editStyle { $0.modify(block) { $0.lines[li].items.remove(at: ii) } }
                selection = nil
            } label: { chipIcon("xmark") }
            .buttonStyle(.plain).foregroundStyle(Paper.muted).accessibilityLabel("移除這個項目").help("移除這個項目")
        }
        .padding(.horizontal, 10).frame(height: Paper.compactHeight)
        .background(selected ? Paper.fill : Paper.surface, in: RoundedRectangle(cornerRadius: Paper.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius).stroke(Paper.ink, lineWidth: Paper.thin))
        .overlay(alignment: .leading) {
            if dropTarget == id {
                RoundedRectangle(cornerRadius: 1).fill(Paper.ink).frame(width: 3, height: Paper.compactHeight + 6)
                    .offset(x: -5)
            }
        }
        .onTapGesture { selection = selected ? nil : id; slot = Slot(block: block, line: li) }
        .draggable(Self.payload(id))
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first else { return false }
            return dropChip(raw, block: block, line: li, index: ii)
        } isTargeted: { on in
            if on { dropTarget = id } else if dropTarget == id { dropTarget = nil }
        }
    }

    /// The free spot after the last chip of a line: shows the insertion bar there and drops at the end.
    private func endSlot(_ block: String, _ li: Int) -> some View {
        let key = "\(block):\(li)"
        return Color.clear.frame(width: 26, height: Paper.compactHeight)
            .overlay(alignment: .leading) {
                if endTarget == key {
                    RoundedRectangle(cornerRadius: 1).fill(Paper.ink).frame(width: 3, height: Paper.compactHeight + 6)
                        .offset(x: -4)
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let raw = items.first else { return false }
                return dropChip(raw, block: block, line: li, index: nil)
            } isTargeted: { on in
                if on { endTarget = key } else if endTarget == key { endTarget = nil }
            }
    }

    // MARK: drag and drop

    private static let blockNames = FooterStyle.blockNames

    private static func payload(_ id: ChipID) -> String { "photolab-chip:\(id.block):\(id.line):\(id.index)" }

    /// What a drag carries: a placed chip, a tray element or a whole block. Anything else is ignored.
    private enum Dragged {
        case chip(block: String, line: Int, index: Int), token(String), block(String)

        init?(_ raw: String) {
            let p = raw.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            if p.count == 4, p[0] == "photolab-chip", let l = Int(p[2]), let i = Int(p[3]) {
                self = .chip(block: p[1], line: l, index: i)
            } else if p.count == 2, p[0] == "photolab-token" {
                self = .token(p[1])
            } else if p.count == 2, p[0] == "photolab-block" {
                self = .block(p[1])
            } else { return nil }
        }
    }

    /// Applies one edit to the style; the editing rules themselves live in FooterStyle (and are unit tested).
    private func edit(_ op: (inout FooterStyle) -> Bool) -> Bool {
        let old = model.effectiveStyle
        var new = old
        let ok = op(&new)
        if ok && new != old {       // a refused or pointless drop must not turn a built-in style into a custom one
            withAnimation(Paper.smooth) { model.editStyle { $0 = new } }
        }
        selection = nil
        dropTarget = nil
        endTarget = nil
        return ok
    }

    /// A placed chip dropped on the tray is taken out of the style.
    private func removeChip(_ raw: String) -> Bool {
        guard case let .chip(b, l, i)? = Dragged(raw) else { return false }
        return edit { $0.removeItem(block: b, line: l, index: i) }
    }

    /// Drop on a chip / the end of a line: `index` is the slot it goes before (nil = the end).
    private func dropChip(_ raw: String, block: String, line: Int, index: Int?) -> Bool {
        guard let item = Dragged(raw) else { return false }
        switch item {
        case .block(let src):
            return edit { $0.swapBlocks(src, block) }
        case .token(let token):
            guard Self.trayTokens.contains(where: { $0.token == token }) else { return false }
            slot = Slot(block: block, line: line)
            return edit { $0.padLines(block, to: line) && $0.insertItem(token, block: block, line: line, before: index) }
        case .chip(let b, let l, let i):
            slot = Slot(block: block, line: line)
            return edit { $0.padLines(block, to: line) && $0.moveItem(fromBlock: b, line: l, index: i, toBlock: block, line: line, before: index) }
        }
    }

    private func move(_ block: String, _ li: Int, _ ii: Int, _ delta: Int) {
        model.editStyle { st in
            st.modify(block) { $0.lines[li].items.swapAt(ii, ii + delta) }
        }
        selection = ChipID(block: block, line: li, index: ii + delta)
    }
}

extension FooterStyle {
    mutating func modify(_ name: String, _ f: (inout StyleBlock) -> Void) {
        switch name {
        case "left": f(&left)
        case "right": f(&right)
        default: f(&center)
        }
    }
}
