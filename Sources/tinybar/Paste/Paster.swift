import AppKit
import Carbon.HIToolbox

@MainActor
enum Paster {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// 本文をペーストボードに入れ、元のアプリを前面に戻してから Cmd+V を送る
    static func paste(_ text: String, into app: NSRunningApplication?) async {
        copy(text)

        guard Accessibility.isTrusted else {
            Alerts.show(
                title: "Copied to clipboard",
                message: "Auto-paste requires Accessibility permission. Press Cmd+V to paste manually."
            )
            return
        }

        // activate() は前面に来るのを待たずに返るので、Cmd+V が元のアプリに届くよう最大 300ms 待つ
        if let app, !app.isActive {
            app.activate()
            for _ in 0..<6 where !app.isActive {
                try? await Task.sleep(for: .milliseconds(50))
            }
            // 前面に戻らないまま送ると、そのとき前面にいる別のアプリに貼ってしまう。コピーは済んでいるので手で貼れる
            guard app.isActive else { return }
        }
        sendCommandV()
    }

    private static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCodeV = CGKeyCode(kVK_ANSI_V)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCodeV, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyCodeV, keyDown: false)
        else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
