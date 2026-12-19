import AppKit

/// clipboard 履歴を一時停止している間だけメニューバーに出す目印。メニューから再開もできる
@MainActor
final class ClipboardPauseStatusItem: NSObject {
    var onResume: @MainActor () -> Void = {}
    private var statusItem: NSStatusItem?

    func show() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Clipboard history paused")
        image?.isTemplate = true
        item.button?.image = image

        let menu = NSMenu()
        menu.autoenablesItems = false
        let title = NSMenuItem(title: "Clipboard history paused", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        let resume = NSMenuItem(title: "Resume", action: #selector(resumeClicked), keyEquivalent: "")
        resume.target = self
        menu.addItem(resume)
        item.menu = menu
        statusItem = item
    }

    func hide() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    @objc private func resumeClicked() {
        onResume()
    }
}
