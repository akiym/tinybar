import AppKit
import TinybarCore

/// 非アクティブ化パネル。開いても前面アプリのフォーカスを奪わないので、ペーストやウィンドウ操作の対象がそのまま残る
final class LauncherPanel: NSPanel {
    var onResignKey: () -> Void = {}
    /// 処理したら true。TextField のフィールドエディタに渡る前に呼ばれる
    var onKeyEquivalent: (NSEvent) -> Bool = { _ in false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: LauncherMetrics.width, height: LauncherMetrics.standard.fieldHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        // 画面共有中にクリップボード履歴が共有先へ映らないようにする。自分の画面には普通に見える
        sharingType = .none
    }

    /// config の hide_from_capture。false ならスクリーンショットや画面共有に映るようになる
    var hidesFromCapture: Bool {
        get { sharingType == .none }
        set { sharingType = newValue ? .none : .readOnly }
    }

    // borderless なパネルはデフォルトでキーになれないため明示する
    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if EditKeyEquivalents.handle(event) { return true }
        if onKeyEquivalent(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey()
    }
}
