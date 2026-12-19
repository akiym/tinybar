import SwiftUI
import TinybarCore

struct LauncherView: View {
    @Bindable var model: LauncherViewModel
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField(placeholder, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: model.metrics.fieldFontSize))
                .padding(.horizontal, 16)
                .frame(height: model.metrics.fieldHeight)
                .focused($isFieldFocused)
                .onSubmit { model.executeSelected() }
                .onExitCommand { model.escape() }
                // "p" + Space で Python に入れるように、Command 行を選んでいる間の Space は Enter 扱いにする
                .onKeyPress(keys: [.space], phases: .down) { press in
                    guard press.modifiers.isEmpty else { return .ignored }
                    return model.executeSelectedCommand() ? .handled : .ignored
                }
                .onKeyPress(.upArrow) {
                    model.moveUp()
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    model.moveSelection(by: 1)
                    return .handled
                }
                // ctrl+P / ctrl+N は ↑ / ↓ と同じ。長押しで連続移動できるよう矢印キーと同じく .repeat も受ける
                .onKeyPress(phases: [.down, .repeat]) { press in
                    guard press.modifiers.contains(.control) else { return .ignored }
                    switch press.key {
                    case "p":
                        model.moveUp()
                        return .handled
                    case "n":
                        model.moveSelection(by: 1)
                        return .handled
                    default:
                        return .ignored
                    }
                }
                .onKeyPress(characters: CharacterSet(charactersIn: "d")) { press in
                    guard press.modifiers.contains(.command), model.mode == .convert else { return .ignored }
                    model.dumpSelected()
                    return .handled
                }
            if let dump = model.dump {
                Divider()
                DumpView(data: dump)
            } else if model.mode == .clipboard, !model.rows.isEmpty {
                Divider()
                HStack(spacing: 0) {
                    rowList(hidesBadge: true)
                        .frame(width: LauncherMetrics.clipboardListWidth, alignment: .top)
                    Divider()
                    VStack(spacing: 0) {
                        ClipboardPreviewView(text: model.selectedClipboardItem?.text ?? "")
                            // 選択が変わったらスクロール位置を先頭に戻す。検索で先頭行の中身だけ変わる場合もあるので index ではなく項目で見る
                            .id(model.selectedClipboardItem)
                        Divider()
                        ClipboardMetadataView(item: model.selectedClipboardItem, metrics: model.metrics)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else if !model.rows.isEmpty {
                Divider()
                rowList(hidesBadge: false)
            }
        }
        .frame(width: LauncherMetrics.width)
        .background(.regularMaterial, in: panelShape)
        // 中身(選択行のハイライトなど)は四角のまま、外枠の角丸で切り抜く
        .clipShape(panelShape)
        .onChange(of: model.focusRequest) { isFieldFocused = true }
        .onAppear { isFieldFocused = true }
    }

    private func rowList(hidesBadge: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.rows, id: \.viewID) { row in
                        if case .header(let title) = row.kind {
                            LauncherSectionHeaderView(title: title, metrics: model.metrics)
                        } else {
                            LauncherRowView(
                                row: row, isSelected: row.id == model.selectedIndex, hidesBadge: hidesBadge,
                                metrics: model.metrics
                            )
                            .id(row.id)
                            .onTapGesture { model.selectedIndex = row.id }
                        }
                    }
                }
            }
            .onChange(of: model.selectedIndex) {
                proxy.scrollTo(model.selectedIndex)
            }
        }
    }

    /// top ではメニューバーから垂れ下がって見えるように上の角を落とす
    private var panelShape: UnevenRoundedRectangle {
        let radius = model.metrics.cornerRadius
        let topRadius: CGFloat = model.position == .top ? 0 : radius
        return UnevenRoundedRectangle(
            topLeadingRadius: topRadius,
            bottomLeadingRadius: radius,
            bottomTrailingRadius: radius,
            topTrailingRadius: topRadius
        )
    }

    private var placeholder: String {
        switch model.mode {
        case .root: "Search…"
        case .clipboard: "Search clipboard history…"
        case .snippets: "Search snippets…"
        case .python: "0x1234+0x5678"
        case .convert: "Text to encode/decode…"
        }
    }
}

/// Dump とクリップボードのプレビューで共通の、選択できる等幅テキストのスクロール表示
struct MonospacedTextView: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
    }
}

struct DumpView: View {
    let data: Data

    var body: some View {
        MonospacedTextView(text: Hexdump.report(data))
    }
}

struct ClipboardPreviewView: View {
    let text: String

    var body: some View {
        MonospacedTextView(text: truncated)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var truncated: String {
        text.count > LauncherMetrics.previewCharacterLimit
            ? String(text.prefix(LauncherMetrics.previewCharacterLimit)) + "…" : text
    }
}

struct ClipboardMetadataView: View {
    let item: ClipboardItem?
    let metrics: LauncherMetrics

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    var body: some View {
        HStack {
            Text(verbatim: "Copied")
                .foregroundStyle(.secondary)
            Spacer()
            Text(item.map { Self.dateFormatter.string(from: $0.copiedAt) } ?? "")
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(height: metrics.metadataRowHeight)
        .font(.system(size: 11))
        .padding(.horizontal, 16)
    }
}

struct LauncherSectionHeaderView: View {
    let title: String
    let metrics: LauncherMetrics

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .frame(height: metrics.headerRowHeight)
            // 選択行と同じく、形状を省くと macOS が角丸にするため四角を明示する
            .background(Color.primary.opacity(0.06), in: Rectangle())
    }
}

struct LauncherRowView: View {
    let row: LauncherRow
    let isSelected: Bool
    /// clipboard の分割表示では全行同じバッジになるので省く
    var hidesBadge = false
    let metrics: LauncherMetrics

    var body: some View {
        HStack(spacing: 12) {
            if let path = row.iconPath {
                Image(nsImage: AppIconCache.shared.icon(forPath: path))
                    .resizable()
                    .frame(width: metrics.iconSize, height: metrics.iconSize)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.system(size: metrics.titleFontSize))
                    .lineLimit(1)
                if metrics.showsSubtitle, let subtitle = row.subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if !hidesBadge {
                Text(row.badge)
                    .font(.system(size: metrics.badgeFontSize))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: metrics.rowHeight)
        // 形状を省くと macOS が角丸にするため、四角を明示する
        .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear, in: Rectangle())
        .contentShape(Rectangle())
    }
}
