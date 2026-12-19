import AppKit
import TinybarCore
import os

@MainActor
final class WindowManager {
    private let logger = Logger(category: "window")

    func perform(_ command: WindowCommand) {
        guard Accessibility.isTrusted else {
            Alerts.showAccessibilityRequired()
            return
        }
        let name = command.rawValue
        let window: AXWindow
        let via: String
        do {
            let focused = try AXWindow.focused()
            window = focused.window
            via = focused.via
        } catch {
            logger.error(name, error)
            return
        }
        // launcher の panel は nonactivating でもキーになるので、
        // そこにフォーカスがある間は focused window が自分自身になる。自分の panel は動かさない
        if window.pid == ProcessInfo.processInfo.processIdentifier {
            logger.info("\(name, privacy: .public): tinybar itself is focused, ignored")
            return
        }
        let app = "\(window.applicationDescription) via \(via)"
        let current: CGRect
        do {
            current = try window.frame()
        } catch {
            logger.error("\(name): \(app)", error)
            return
        }

        let screens = NSScreen.screens.map { Self.flipped($0.visibleFrame) }
        guard !screens.isEmpty else {
            logger.error("\(name, privacy: .public): no screens")
            return
        }
        guard let target = LayoutEngine.target(for: command, current: current, screens: screens) else {
            logger.info("\(name, privacy: .public): only one display")
            return
        }

        let failures = window.setFrame(target)
        for failure in failures {
            logger.error("\(name): \(app)", failure)
        }
        // set が success を返してもアプリ側の制約で押し戻されることがあるので、実際の frame と突き合わせる
        let after = (try? window.frame()).map(Self.describe) ?? "unreadable"
        let summary = "\(Self.describe(current)) -> \(Self.describe(target)), actual \(after)"
        if failures.isEmpty, after == Self.describe(target) {
            logger.info("\(name, privacy: .public): \(app, privacy: .public): \(summary, privacy: .public)")
        } else {
            logger.error("\(name, privacy: .public): \(app, privacy: .public): \(summary, privacy: .public)")
        }
    }

    private static func describe(_ rect: CGRect) -> String {
        "(\(Int(rect.minX.rounded())), \(Int(rect.minY.rounded())), \(Int(rect.width.rounded())), \(Int(rect.height.rounded())))"
    }

    /// NSScreen は左下原点・上向き y、AX は主ディスプレイ左上原点・下向き y
    private static func flipped(_ rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens[0].frame.height
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
