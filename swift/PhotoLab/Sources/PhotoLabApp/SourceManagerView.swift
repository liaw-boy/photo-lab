import SwiftUI

/// The list of sources: folders (with how many photos each holds) and the imported photos.
struct SourceManagerView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// The list before the last removal, for 復原移除.
    @State private var before: (folders: [URL], imported: [URL])?

    var body: some View {
        VStack(alignment: .leading, spacing: Paper.gap) {
            Text("來源管理").font(.system(size: 18, weight: .bold))
            Text("這裡只是從清單移除，不會刪除任何照片。「已輸出」以目前的輸出資料夾計算。").font(.system(size: 12))
                .foregroundStyle(Paper.muted)
            ScrollView {
                VStack(spacing: Paper.inner) {
                    row(title: "全部照片", subtitle: "所有資料夾與已匯入的照片", count: nil,
                        active: model.view == .all, select: { model.view = .all }, remove: nil)
                    ForEach(model.folders, id: \.self) { f in
                        row(title: f.lastPathComponent, subtitle: f.path, count: model.folderCounts[f],
                            exported: model.exportedCounts[f],
                            active: model.view == .folder(f),
                            missing: !FileManager.default.fileExists(atPath: f.path),
                            select: { model.view = .folder(f) }, remove: { removing { model.removeFolder(f) } })
                    }
                    if !model.imported.isEmpty {
                        row(title: "已匯入", subtitle: "單獨匯入的照片", count: model.importedCount ?? model.imported.count,
                            exported: model.importedExported,
                            active: model.view == .imported, select: { model.view = .imported },
                            remove: { removing { model.clearImported() } })
                    }
                }
                .animation(Paper.smooth, value: model.folders)
                .animation(Paper.smooth, value: model.imported.isEmpty)
            }
            .frame(minHeight: 220)
            HStack {
                Button { before = nil; model.chooseFolder() } label: { Label("加入資料夾", systemImage: "plus") }.buttonStyle(PaperButtonStyle(compact: true)).disabled(model.busy)
                Button { before = nil; model.choosePhotos() } label: { Label("匯入照片", systemImage: "plus") }.buttonStyle(PaperButtonStyle(compact: true)).disabled(model.busy)
                Button("清除失效項目") { removing { model.clearMissing() } }.buttonStyle(PaperButtonStyle(compact: true))
                    .help("從清單拿掉找不到的資料夾與照片（例如外接硬碟沒有接上）")
                if let b = before {
                    Button("復原移除") {
                        before = nil
                        model.restoreSources(folders: b.folders, imported: b.imported)
                    }
                    .buttonStyle(PaperButtonStyle(compact: true))
                }
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(PaperButtonStyle(filled: true, compact: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640)
        .background(Paper.bg)
        .onExitCommand { dismiss() }
        .onAppear { model.countsShowExported = true; model.refreshCounts() }
        .onDisappear { model.countsShowExported = false }
    }

    private func removing(_ change: () -> Void) {
        let old = (folders: model.folders, imported: model.imported)
        change()
        if old.folders != model.folders || old.imported != model.imported { before = old }
    }

    private func row(title: String, subtitle: String, count: Int?, exported: Int? = nil, active: Bool,
                     missing: Bool = false,
                     select: @escaping () -> Void, remove: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            Button(action: select) {
                HStack(spacing: 10) {
                    Image(systemName: active ? "largecircle.fill.circle" : "circle").font(Paper.glyph).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 13, weight: .semibold))
                        Text(missing ? "找不到這個資料夾" : subtitle).font(.system(size: 11))
                            .foregroundStyle(missing ? Paper.alert : Paper.muted).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if let count {
                        Text(exported.map { "\(count) 張 · 已輸出 \($0)" } ?? "\(count) 張")
                            .font(.system(size: 12)).foregroundStyle(Paper.muted)
                            .help("已輸出：目前的輸出資料夾裡已有它的輸出檔")
                    }
                }
                .padding(.vertical, 10).padding(.leading, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            if let remove {
                Button("移除", action: remove).buttonStyle(PaperButtonStyle(compact: true))
                    .accessibilityLabel("移除 \(title)").help("只從清單移除，不會刪除任何檔案")
            }
        }
        .padding(.trailing, 10)
        .background(Paper.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Paper.ink, lineWidth: active ? Paper.line : Paper.thin))
    }
}
