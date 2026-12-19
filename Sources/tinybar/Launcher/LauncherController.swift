import AppKit
import SwiftUI
import TinybarCore

@MainActor
final class LauncherController {
    let model = LauncherViewModel()
    private let panel = LauncherPanel()
    private let inputSource = InputSourceSwitcher()
    private var previousApp: NSRunningApplication?
    /// 開いている間に選ぶ入力ソースの ID。nil なら切り替えない
    var inputSourceID: String?
    var onExecute: (LauncherAction, NSRunningApplication?) -> Void = { _, _ in }

    init() {
        let hosting = NSHostingView(rootView: LauncherView(model: model))
        // ウィンドウの高さは resize/position で決めるので、SwiftUI 側のサイズ提案は使わない
        hosting.sizingOptions = []
        panel.contentView = hosting
        model.onRowsChanged = { [weak self] in self?.resize() }
        model.onDismiss = { [weak self] in self?.dismiss() }
        model.onExecute = { [weak self] action in
            guard let self else { return }
            let app = previousApp
            dismiss()
            onExecute(action, app)
        }
        panel.onResignKey = { [weak self] in self?.dismiss() }
        panel.onKeyEquivalent = { [weak self] event in self?.handleKeyEquivalent(event) ?? false }
    }

    // SwiftUI の onKeyPress(keys:) には cmd 付きの Return や Delete が届かなかったので、cmd+Return と削除(ctrl+X)は
    // AppKit 側で受ける。ctrl+P/N や cmd+D は LauncherView の onKeyPress で受けている
    private func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers
        if flags == .command, key == "\r" { return model.executeAlternate() }
        if flags == .control, key == "x" { return model.deleteSelected() }
        return false
    }

    var hidesFromCapture: Bool {
        get { panel.hidesFromCapture }
        set { panel.hidesFromCapture = newValue }
    }

    func show(mode: LauncherMode) {
        if !panel.isVisible {
            previousApp = NSWorkspace.shared.frontmostApplication
            if let inputSourceID {
                inputSource.activate(id: inputSourceID)
            }
        }
        model.start(mode: mode)
        position(on: screenUnderMouse())
        panel.makeKeyAndOrderFront(nil)
        model.focusRequest += 1
    }

    func toggle(mode: LauncherMode) {
        if panel.isVisible, model.mode == mode {
            dismiss()
        } else {
            show(mode: mode)
        }
    }

    func dismiss() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        model.reset()
        inputSource.restore()
    }

    private func resize() {
        let height = model.panelHeight
        let width = LauncherMetrics.width
        let frame = panel.frame
        panel.setFrame(
            NSRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height), display: true)
    }

    private func position(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let height = panel.frame.height
        let width = LauncherMetrics.width
        let x = visible.midX - width / 2
        // visibleFrame はメニューバーを除いた領域なので、maxY に揃えるとメニューバー直下に垂れる
        let top =
            switch model.position {
            case .center: visible.maxY - visible.height / 8
            case .top: visible.maxY
            }
        panel.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: true)
    }

    private func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}
