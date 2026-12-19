import AppKit
import TinybarCore

@MainActor
enum Alerts {
    private static let accessibilityTitle = "Accessibility permission required"
    private static let accessibilityMessage =
        "Window management and auto-paste require tinybar to be allowed in System Settings > Privacy & Security > Accessibility.\n\nIf it already appears to be allowed, a rebuild changed the code signature and the old permission no longer applies. Turn tinybar off and back on in the list."

    static func show(title: String, message: String) {
        if writeToStandardErrorIfIsolated(title: title, message: message) { return }
        makeAlert(title: title, message: message).runModal()
    }

    static func showAccessibilityRequired() {
        if writeToStandardErrorIfIsolated(title: accessibilityTitle, message: accessibilityMessage) { return }
        let alert = makeAlert(title: accessibilityTitle, message: accessibilityMessage)
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Close")
        if alert.runModal() == .alertFirstButtonReturn {
            Accessibility.openSystemSettings()
        }
    }

    // e2e ではモーダルが main スレッドを止めて control socket が応答できなくなるので、出さずに stderr へ書く
    private static func writeToStandardErrorIfIsolated(title: String, message: String) -> Bool {
        guard AppPaths.locations.isIsolated else { return false }
        StandardError.print(AppLocations.alertLine(title: title, message: message))
        return true
    }

    // accessory アプリのままだとアラートが他アプリの背後に出るので、先に前面へ出す
    private static func makeAlert(title: String, message: String) -> NSAlert {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        return alert
    }
}
