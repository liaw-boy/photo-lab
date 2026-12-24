import SwiftUI

/// The paper-wireframe look: cards with ink outlines, outlined buttons, a solid ink main button, grey selected
/// segments, system font. Every colour has a light and a dark value and follows the window's appearance.
enum Paper {
    private static func dyn(_ light: CGFloat, _ dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            NSColor(white: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light, alpha: 1)
        })
    }
    static let ink = dyn(0.047, 0.92)       // outlines, text, solid buttons
    static let onInk = dyn(1, 0.08)         // text and ticks drawn on ink
    static let surface = dyn(1, 0.17)       // cards and controls
    static let bg = dyn(0.94, 0.11)         // window
    static let fill = dyn(0.93, 0.24)       // quiet fills inside a card
    static let muted = dyn(0.40, 0.67)     // at least 4.5:1 on bg, fill and surface
    static let thumb = dyn(1, 0.38)         // the chosen segment: lighter than its track in both modes
    static let canvas = dyn(0.85, 0.06)     // behind the preview
    /// Destructive actions and problems: a flat red, at least 4.5:1 on surface and fill.
    static let alert = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 1, green: 0.55, blue: 0.5, alpha: 1)
            : NSColor(srgbRed: 0.7, green: 0.13, blue: 0.1, alpha: 1)
    })
    static let line: CGFloat = 1.5          // outline of a card
    static let thin: CGFloat = 1.0          // outline of a control inside a card
    static let radius: CGFloat = 12         // card corner
    static let controlRadius: CGFloat = 8
    static let gap: CGFloat = 10            // between cards, and between groups inside a card
    static let inner: CGFloat = 6           // between controls of one group
    static let pad: CGFloat = 12            // card padding
    static let controlHeight: CGFloat = 30
    static let compactHeight: CGFloat = 26
    static let quick = Animation.easeOut(duration: 0.15)      // selection, photos, dialogs, marks
    static let smooth = Animation.easeInOut(duration: 0.22)   // things that move or change size
    /// For content that takes the place of other content: no moment with both texts on top of each other.
    nonisolated(unsafe) static let swap = AnyTransition.asymmetric(insertion: .opacity, removal: .identity)
    static let mark = Font.system(size: 10, weight: .bold)      // chevrons, ticks, crosses
    static let glyph = Font.system(size: 11)                    // icons beside text
}

struct PaperCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Paper.gap) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Paper.muted)
            content
        }
        .font(.system(size: 13))
        .padding(Paper.pad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paper.surface, in: RoundedRectangle(cornerRadius: Paper.radius))
        .clipShape(RoundedRectangle(cornerRadius: Paper.radius))         // while the card grows its content is already full size
        .overlay(RoundedRectangle(cornerRadius: Paper.radius).stroke(Paper.ink, lineWidth: Paper.line))
    }
}

/// A faint tint under the pointer for clickable things that are not `PaperButtonStyle` buttons.
struct PaperHover: ViewModifier {
    var active = true
    var radius = Paper.controlRadius
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: radius).fill(Paper.ink.opacity(hover && active && enabled ? 0.07 : 0))
                .allowsHitTesting(false))
            .onHover { hover = $0 }
    }
}

struct PaperButtonStyle: ButtonStyle {
    var filled = false
    var compact = false
    var destructive = false

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    /// A view of its own because hover and enabled state need one.
    private struct Face: View {
        let style: PaperButtonStyle
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        var body: some View {
            let lit = enabled && (hover || configuration.isPressed)
            configuration.label
                .font(.system(size: 13, weight: style.filled ? .bold : .regular))
                .foregroundStyle(style.destructive ? Paper.alert : style.filled ? Paper.onInk : Paper.ink)
                .padding(.horizontal, 12)
                .frame(height: style.compact ? Paper.compactHeight : Paper.controlHeight)
                .background(style.filled ? Paper.ink.opacity(lit ? 0.8 : 1) : (lit ? Paper.fill : Paper.surface),
                            in: RoundedRectangle(cornerRadius: Paper.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius).stroke(Paper.ink, lineWidth: Paper.thin))
                .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.85 : 1)
                .animation(Paper.quick, value: style.filled)
                .onHover { hover = $0 }
        }
    }
}

/// Check box: a rounded square with the same ink outline as the cards, filled with an onInk tick when on.
struct PaperCheckboxStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4.5)
                        .fill(configuration.isOn ? Paper.ink : Paper.surface)
                    RoundedRectangle(cornerRadius: 4.5).stroke(Paper.ink, lineWidth: Paper.line)
                    if configuration.isOn {
                        Image(systemName: "checkmark").font(Paper.mark).foregroundStyle(Paper.onInk)
                    }
                }
                .frame(width: 17, height: 17)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// Switch: a pill that is solid ink when on, outlined when off.
struct PaperSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? Paper.ink : Paper.fill)
                    Capsule().stroke(Paper.ink, lineWidth: Paper.line)
                    Circle().fill(Paper.surface)
                        .overlay(Circle().stroke(Paper.ink, lineWidth: configuration.isOn ? 0 : Paper.thin))
                        .frame(width: 16, height: 16).padding(.horizontal, 3)
                }
                .frame(width: 36, height: 22)
                .animation(Paper.quick, value: configuration.isOn)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// One ratio tile: a pictogram (outer frame = the canvas, filled block = the photo) over its label.
struct RatioTile: View {
    let label: String
    let value: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                RatioGlyph(value: value, color: selected ? Paper.onInk : Paper.ink).frame(width: 28, height: 28)
                Text(label).font(.system(size: 11, weight: selected ? .bold : .regular))
            }
            .foregroundStyle(selected ? Paper.onInk : Paper.ink)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(selected ? Paper.ink : Paper.fill, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Paper.ink, lineWidth: Paper.thin))
            .modifier(PaperHover(active: !selected, radius: 10))
            .animation(Paper.quick, value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct RatioGlyph: View {
    let value: String
    let color: Color
    private static let table: [String: (Double, Double)] = [
        "1:1": (1, 1), "2:3": (2, 3), "3:2": (3, 2), "4:5": (4, 5), "3:4": (3, 4), "5:4": (5, 4),
        "9:16": (9, 16), "16:9": (16, 9),
    ]

    var body: some View {
        Canvas { ctx, size in
            let u = size.width / 56            // drawn for a 56 unit square, like the Python tiles
            let box = 48.0
            func rect(_ w: Double, _ h: Double) -> CGRect {
                CGRect(x: (56 - w) / 2 * u, y: (56 - h) / 2 * u, width: w * u, height: h * u)
            }
            if value == "original" {
                ctx.fill(Path(roundedRect: rect(box, box * 2 / 3), cornerRadius: 4 * u), with: .color(color))
                return
            }
            var ow = box, oh = box * 0.74
            if value != "even", let r = Self.table[value] {
                let s = box / max(r.0, r.1)
                ow = (r.0 * s).rounded(); oh = (r.1 * s).rounded()
            }
            let outer = rect(ow, oh).insetBy(dx: 1.5 * u, dy: 1.5 * u)
            ctx.stroke(Path(roundedRect: outer, cornerRadius: 6 * u), with: .color(color), lineWidth: 3 * u)
            var iw = (ow * 0.62).rounded(), ih = (oh * 0.62).rounded()
            if value == "even" { iw = ow - 16; ih = oh - 16 }
            else if ["3:2", "16:9", "5:4"].contains(value) { iw = (ow * 0.7).rounded(); ih = (oh * 0.52).rounded() }
            ctx.fill(Path(roundedRect: rect(max(iw, 6), max(ih, 6)), cornerRadius: 3 * u), with: .color(color))
        }
    }
}

/// Segmented control in the macOS manner: a grey track with a surface thumb that slides to the chosen segment.
struct PaperSegmented<Value: Hashable>: View {
    let options: [(label: String, value: Value)]
    @Binding var selection: Value
    @Namespace private var thumb
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i]
                let on = o.value == selection
                Button {
                    guard !on else { return }
                    withAnimation(Paper.smooth) { selection = o.value }
                } label: {
                    Text(o.label)
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .foregroundStyle(Paper.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: Paper.compactHeight - 4)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: Paper.controlRadius - 2, style: .continuous)
                                    .fill(Paper.thumb)
                                    .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius - 2, style: .continuous)
                                        .strokeBorder(Paper.ink.opacity(0.5), lineWidth: Paper.thin))
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Rectangle())
                        .modifier(PaperHover(active: !on, radius: Paper.controlRadius - 2))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Paper.fill, in: RoundedRectangle(cornerRadius: Paper.controlRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius, style: .continuous)
            .stroke(Paper.ink, lineWidth: Paper.thin))
        .opacity(enabled ? 1 : 0.4)
        .accessibilityElement(children: .contain)
    }
}

/// Items wrap onto the next row when the line is too narrow.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 400, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = arrange(bounds.width, subviews)
        for (i, p) in r.points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxW: CGFloat = 0
        var pts: [CGPoint] = []
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            pts.append(CGPoint(x: x, y: y))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            maxW = max(maxW, x - spacing)
        }
        return (pts, CGSize(width: maxW, height: y + rowH))
    }
}

extension Color {
    init(hex: String) {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

// MARK: own controls (no system text field / menu / slider / alert look)

/// Text field: a plain field inside the same outlined box as the buttons; the outline thickens while typing.
struct PaperTextField: View {
    let placeholder: String
    @Binding var text: String
    var limit: Int?
    var onSubmit: () -> Void = {}
    var autofocus = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Paper.muted))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Paper.ink)
            .focused($focused)
            .onSubmit(onSubmit)
            .onChange(of: text) { _, t in if let limit, t.count > limit { text = String(t.prefix(limit)) } }
            .padding(.horizontal, 10).frame(height: Paper.controlHeight)
            .background(Paper.surface, in: RoundedRectangle(cornerRadius: Paper.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Paper.controlRadius)
                .stroke(Paper.ink, lineWidth: focused ? 2 : Paper.thin))
            .accessibilityLabel(placeholder)
            .onAppear { if autofocus { DispatchQueue.main.async { focused = true } } }
    }
}

/// Slider: an outlined track filled with ink up to a round knob. Drag or click anywhere on it; ← → (and VoiceOver)
/// move it by `step`.
struct PaperSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let label: String
    var valueText: String?
    @Environment(\.isEnabled) private var enabled
    @FocusState private var focused: Bool
    @GestureState private var dragging = false
    private let knob: CGFloat = 16

    /// The drag or key press that is changing a value right now, so that undo takes all of it as one step.
    static private(set) var edit: (key: String, window: Double)?
    private static var drags = 0

    var body: some View {
        GeometryReader { g in
            let span = max(1, g.size.width - knob)
            let t = CGFloat(min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound))))
            ZStack(alignment: .leading) {
                Capsule().fill(Paper.fill).frame(height: 6)
                    .overlay(Capsule().stroke(Paper.ink.opacity(0.6), lineWidth: Paper.thin))
                Capsule().fill(Paper.ink).frame(width: knob / 2 + t * span, height: 6)
                Circle().fill(Paper.surface)
                    .overlay(Circle().stroke(Paper.ink, lineWidth: focused ? 3 : Paper.line))
                    .frame(width: knob, height: knob)
                    .offset(x: t * span)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($dragging) { _, on, _ in on = true }.onChanged { v in
                guard enabled else { return }
                if Self.edit == nil { Self.drags += 1; Self.edit = ("drag \(Self.drags)", .infinity) }
                let f = Double(min(1, max(0, (v.location.x - knob / 2) / span)))
                value = range.lowerBound + f * (range.upperBound - range.lowerBound)
            }.onEnded { _ in Self.edit = nil })
        }
        .frame(height: 20)
        .onChange(of: dragging) { _, on in if !on { Self.edit = nil } }     // also when the drag is cut short
        .onDisappear { if dragging { Self.edit = nil } }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.leftArrow) { nudge(-step); return .handled }
        .onKeyPress(.rightArrow) { nudge(step); return .handled }
        .opacity(enabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText ?? String(format: "%g", value))
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: nudge(step)
            case .decrement: nudge(-step)
            @unknown default: break
            }
        }
    }

    private func nudge(_ d: Double) {
        Self.edit = ("nudge \(label)", 1)
        value = min(range.upperBound, max(range.lowerBound, value + d))
        Self.edit = nil
    }
}

/// One line of a `PaperDropdown`: a choice (ticked when current), a section header or a divider.
struct MenuEntry {
    enum Kind { case item, header, divider }
    var kind = Kind.item
    var label = ""
    var checked = false
    var action: () -> Void = {}

    static func item(_ label: String, checked: Bool = false, _ action: @escaping () -> Void) -> MenuEntry {
        MenuEntry(label: label, checked: checked, action: action)
    }
    static func header(_ label: String) -> MenuEntry { MenuEntry(kind: .header, label: label) }
    static let divider = MenuEntry(kind: .divider)
}

/// Drop-down drawn in the app's own style: an outlined button that opens a card of choices.
/// ↑ ↓ move, Return picks, Esc closes; the mouse highlights the row under it.
struct PaperDropdown<Label: View>: View {
    let entries: [MenuEntry]
    var compact = true
    var accessibility = ""
    @ViewBuilder var label: Label
    @State private var open = false
    @State private var hot: Int?
    @FocusState private var listFocused: Bool

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                label
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(Paper.mark)
                    .rotationEffect(.degrees(open ? 180 : 0)).animation(Paper.quick, value: open)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PaperButtonStyle(compact: compact))
        .accessibilityLabel(accessibility)
        .accessibilityValue(entries.first(where: { $0.checked })?.label ?? "")
        .popover(isPresented: $open, arrowEdge: .bottom) { list }
    }

    private var picks: [Int] { entries.indices.filter { entries[$0].kind == .item } }

    /// Content height, row by row (a flat 28 pt per entry left a blank band under headers and dividers).
    private var listHeight: CGFloat {
        let rows = entries.indices.reduce(CGFloat(0)) { h, i in
            switch entries[i].kind {
            case .item: return h + 26
            case .divider: return h + 9
            case .header: return h + 15 + (i == 0 ? 4 : 10)
            }
        }
        return rows + CGFloat(max(0, entries.count - 1)) + 12
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(entries.indices, id: \.self) { i in row(i) }
            }
            .padding(6)
        }
        .frame(minWidth: 220, idealHeight: min(listHeight, 380), maxHeight: 380)
        .fixedSize(horizontal: false, vertical: true)
        .background(Paper.surface)
        .focusable()
        .focusEffectDisabled()
        .focused($listFocused)
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.return) { if let hot { pick(hot) }; return .handled }
        .onAppear {
            hot = entries.firstIndex(where: { $0.kind == .item && $0.checked }) ?? picks.first
            DispatchQueue.main.async { listFocused = true }
        }
    }

    @ViewBuilder private func row(_ i: Int) -> some View {
        let e = entries[i]
        switch e.kind {
        case .divider:
            Rectangle().fill(Paper.ink.opacity(0.15)).frame(height: 1).padding(.vertical, 4)
        case .header:
            Text(e.label).font(.system(size: 11, weight: .semibold)).foregroundStyle(Paper.muted)
                .padding(.horizontal, 8).padding(.top, i == 0 ? 2 : 8).padding(.bottom, 2)
        case .item:
            Button { pick(i) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(Paper.mark).opacity(e.checked ? 1 : 0)
                    Text(e.label).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 13, weight: e.checked ? .semibold : .regular))
                .foregroundStyle(hot == i ? Paper.onInk : Paper.ink)
                .padding(.horizontal, 8).frame(height: 26)
                .background(hot == i ? Paper.ink : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { if $0 { hot = i } }
            .accessibilityAddTraits(e.checked ? .isSelected : [])
        }
    }

    private func move(_ d: Int) {
        let p = picks
        guard !p.isEmpty else { return }
        let at = hot.flatMap { p.firstIndex(of: $0) } ?? (d > 0 ? -1 : p.count)
        hot = p[min(p.count - 1, max(0, at + d))]
    }

    private func pick(_ i: Int) {
        open = false
        guard entries.indices.contains(i) else { return }       // the list got shorter while it was open
        let a = entries[i].action
        DispatchQueue.main.async(execute: a)      // after the popover is gone (a choice may open a panel)
    }
}

/// A drop-down that always shows the current choice.
struct PaperMenu: View {
    let title: String
    let options: [(label: String, value: String)]
    @Binding var selection: String

    var body: some View {
        HStack {
            if !title.isEmpty { Text(title).font(.system(size: 12)) }
            PaperDropdown(entries: options.map { o in .item(o.label, checked: o.value == selection) { selection = o.value } },
                          accessibility: title) {
                Text(options.first(where: { $0.value == selection })?.label ?? "").lineLimit(1)
            }
        }
    }
}

/// A button of a `paperDialog`. `.primary` answers Return, `.cancel` answers Esc.
struct DialogButton {
    enum Role { case normal, primary, destructive, cancel }
    let label: String
    var role = Role.normal
    var action: () -> Void = {}
}

/// Modal card over a dimmed window, in place of the system alert. Optional one-line text field.
struct PaperDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String
    var field: (placeholder: String, text: Binding<String>)?
    let buttons: [DialogButton]

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.28).ignoresSafeArea()
                        .contentShape(Rectangle()).onTapGesture {}     // swallow clicks behind the card
                    card.transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
        }
        .animation(Paper.quick, value: isPresented)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 16, weight: .bold))
            if !message.isEmpty {
                Text(message).font(.system(size: 13)).foregroundStyle(Paper.ink.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let field {
                // Return goes to the primary button (.defaultAction); no onSubmit, so it cannot fire twice
                PaperTextField(placeholder: field.placeholder, text: field.text, limit: 30, autofocus: true)
            }
            HStack(spacing: 8) {
                Spacer()
                ForEach(buttons.indices, id: \.self) { i in
                    let b = buttons[i]
                    Button(b.label) { press(b) }
                        .buttonStyle(PaperButtonStyle(filled: b.role == .primary, destructive: b.role == .destructive))
                        .keyboardShortcut(b.role == .primary ? .defaultAction : b.role == .cancel ? .cancelAction : nil)
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .padding(20)
        .frame(width: 440)
        .background(Paper.surface, in: RoundedRectangle(cornerRadius: Paper.radius + 2))
        .overlay(RoundedRectangle(cornerRadius: Paper.radius + 2).stroke(Paper.ink, lineWidth: Paper.line))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(title)
    }

    private func press(_ b: DialogButton) {
        b.action()                  // first: closing counts as 取消 for a dialog that holds a question
        isPresented = false
    }
}

/// 系統設定 > 輔助使用 > 減少動態效果: everything below changes at once instead of sliding or springing.
private struct RespectReduceMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content.transaction { if reduce { $0.animation = nil; $0.disablesAnimations = true } }
    }
}

extension View {
    func respectReduceMotion() -> some View { modifier(RespectReduceMotion()) }

    func paperDialog(_ title: String, isPresented: Binding<Bool>, message: String = "",
                     field: (placeholder: String, text: Binding<String>)? = nil,
                     buttons: [DialogButton]) -> some View {
        modifier(PaperDialogModifier(isPresented: isPresented, title: title, message: message, field: field,
                                     buttons: buttons))
    }
}
