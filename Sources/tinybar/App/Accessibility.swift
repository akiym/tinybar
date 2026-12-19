import AppKit
import ApplicationServices
import TinybarCore

@MainActor
enum Accessibility {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func promptIfNeeded() {
        // 隔離中(e2e)に毎回システムの許可ダイアログが出ると、手元の Mac で流すたびに画面を塞ぐ
        guard !AppPaths.locations.isIsolated else { return }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    nonisolated static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    /// `tinybar accessibility` が未許可のときに出す案内
    nonisolated static let notGrantedMessage = """
        not granted
        Allow tinybar in System Settings > Privacy & Security > Accessibility:
          open "\(settingsURL.absoluteString)"
        If it already appears to be allowed, a rebuild changed the code signature; turn tinybar off and back on in the list.
        """

    static func openSystemSettings() {
        NSWorkspace.shared.open(settingsURL)
    }
}
