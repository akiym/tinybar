import Foundation

#if canImport(CoreGraphics)
// macOS 27 SDK では Foundation が CoreGraphics を再エクスポートしないため、CGFloat を使うには明示的に import する
import CoreGraphics
#endif

/// パネルの寸法とフォント。position によって切り替える
public struct LauncherMetrics: Sendable {
    public static let width: CGFloat = 640
    public static let clipboardListWidth: CGFloat = 300
    /// 巨大なクリップボード項目をそのまま Text に渡すと固まるので、プレビューはここまでで切る
    public static let previewCharacterLimit = 64 * 1024

    public var fieldHeight: CGFloat
    public var fieldFontSize: CGFloat
    public var rowHeight: CGFloat
    public var titleFontSize: CGFloat
    /// 候補行の 2 行目(アプリのパスなど)を出すか
    public var showsSubtitle: Bool
    public var iconSize: CGFloat
    public var badgeFontSize: CGFloat
    /// convert モードの Decode / Encode 見出し行
    public var headerRowHeight: CGFloat
    /// プレビュー下の Copied 行
    public var metadataRowHeight: CGFloat
    public var cornerRadius: CGFloat

    public static let standard = LauncherMetrics(
        fieldHeight: 56,
        fieldFontSize: 22,
        rowHeight: 44,
        titleFontSize: 15,
        showsSubtitle: true,
        iconSize: 28,
        badgeFontSize: 10,
        headerRowHeight: 24,
        metadataRowHeight: 24,
        cornerRadius: 12
    )

    /// メニューバーに揃えた寸法。文字は menuBarFont と同じ system 13pt、候補行はメニュー項目と同じ 1 行 24pt、アイコン 16pt
    public static let menu = LauncherMetrics(
        fieldHeight: 28,
        fieldFontSize: 13,
        rowHeight: 24,
        titleFontSize: 13,
        showsSubtitle: false,
        iconSize: 16,
        badgeFontSize: 11,
        headerRowHeight: 20,
        metadataRowHeight: 20,
        cornerRadius: 8
    )

    public func height(contentHeight: CGFloat) -> CGFloat {
        // 1 は入力欄と候補の間の Divider
        contentHeight > 0 ? fieldHeight + 1 + contentHeight : fieldHeight
    }

    public func height(of row: LauncherRow) -> CGFloat {
        row.isSelectable ? rowHeight : headerRowHeight
    }

    public func contentHeight(of rows: [LauncherRow]) -> CGFloat {
        rows.reduce(0) { $0 + height(of: $1) }
    }
}
