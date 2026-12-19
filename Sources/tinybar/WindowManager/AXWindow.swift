import AppKit
import ApplicationServices

enum AXWindowError: Error, CustomStringConvertible {
    case focusedApplication(AXError)
    case focusedWindow(AXError)
    case read(attribute: String, AXError)
    case unexpectedType(attribute: String)
    case set(attribute: String, AXError, settable: Bool?)

    var description: String {
        switch self {
        case .focusedApplication(let error):
            return "no focused application (\(error.name))"
        case .focusedWindow(let error):
            return "no focused window (\(error.name))"
        case .read(let attribute, let error):
            return "cannot read \(attribute) (\(error.name))"
        case .unexpectedType(let attribute):
            return "\(attribute) has unexpected type"
        case .set(let attribute, let error, let settable):
            let settableText = settable.map { $0 ? "settable" : "not settable" } ?? "settable: unknown"
            return "cannot set \(attribute) (\(error.name), \(settableText))"
        }
    }
}

extension AXError {
    var name: String {
        switch self {
        case .success: return "success"
        case .failure: return "failure"
        case .illegalArgument: return "illegalArgument"
        case .invalidUIElement: return "invalidUIElement"
        case .invalidUIElementObserver: return "invalidUIElementObserver"
        case .cannotComplete: return "cannotComplete"
        case .attributeUnsupported: return "attributeUnsupported"
        case .actionUnsupported: return "actionUnsupported"
        case .notificationUnsupported: return "notificationUnsupported"
        case .notImplemented: return "notImplemented"
        case .notificationAlreadyRegistered: return "notificationAlreadyRegistered"
        case .notificationNotRegistered: return "notificationNotRegistered"
        case .apiDisabled: return "apiDisabled"
        case .noValue: return "noValue"
        case .parameterizedAttributeUnsupported: return "parameterizedAttributeUnsupported"
        case .notEnoughPrecision: return "notEnoughPrecision"
        @unknown default: return "AXError(\(rawValue))"
        }
    }
}

/// フォーカス中ウィンドウの AXUIElement ラッパ。座標は主ディスプレイ左上原点・下向き y
struct AXWindow {
    let element: AXUIElement

    /// システム全体の focused application が取れないアプリ (noValue を返す) があるので、
    /// その場合は NSWorkspace の前面アプリの pid からアプリ要素を作る。
    /// focused window も無ければ main window で代用する。使った経路は `via` に残す
    static func focused() throws -> (window: AXWindow, via: String) {
        let system = AXUIElementCreateSystemWide()
        var via: [String] = []
        let app: AXUIElement
        do {
            app = try element(
                of: system, attribute: kAXFocusedApplicationAttribute, onError: AXWindowError.focusedApplication)
        } catch {
            guard let frontmost = NSWorkspace.shared.frontmostApplication else { throw error }
            app = AXUIElementCreateApplication(frontmost.processIdentifier)
            via.append("frontmostApplication")
        }
        let window: AXUIElement
        do {
            window = try element(of: app, attribute: kAXFocusedWindowAttribute, onError: AXWindowError.focusedWindow)
        } catch {
            guard
                let main = try? element(
                    of: app, attribute: kAXMainWindowAttribute, onError: AXWindowError.focusedWindow)
            else {
                throw error
            }
            window = main
            via.append("mainWindow")
        }
        return (AXWindow(element: window), via.isEmpty ? "focused" : via.joined(separator: "+"))
    }

    var pid: pid_t? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        return pid
    }

    var applicationDescription: String {
        guard let pid else { return "unknown app" }
        let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "unknown bundle"
        return "\(bundleID) (pid \(pid))"
    }

    func frame() throws -> CGRect {
        let position = try point(kAXPositionAttribute)
        let dimensions = try size(kAXSizeAttribute)
        return CGRect(origin: position, size: dimensions)
    }

    /// サイズ → 位置 → サイズ の順に設定する。先に縮めないと位置が画面端で押し戻され、
    /// 最後にもう一度サイズを入れないと最小サイズ制約のあるアプリでずれる。
    /// 1 段階が失敗しても残りは試す。どの段階で拒否されたかをログに残すため
    func setFrame(_ frame: CGRect) -> [AXWindowError] {
        var size = frame.size
        var origin = frame.origin
        var failures: [AXWindowError] = []
        for (attribute, value) in [
            (kAXSizeAttribute, AXValueCreate(.cgSize, &size)),
            (kAXPositionAttribute, AXValueCreate(.cgPoint, &origin)),
            (kAXSizeAttribute, AXValueCreate(.cgSize, &size)),
        ] {
            if let failure = set(attribute, value) { failures.append(failure) }
        }
        return failures
    }

    private static func element(
        of parent: AXUIElement, attribute: String, onError: (AXError) -> AXWindowError
    ) throws -> AXUIElement {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(parent, attribute as CFString, &value)
        guard error == .success else { throw onError(error) }
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw AXWindowError.unexpectedType(attribute: attribute)
        }
        // CF 型への as? は常に成功扱いで検査にならないので、CFGetTypeID で確かめたうえで as! にする
        return (value as! AXUIElement)  // swiftlint:disable:this force_cast
    }

    private func axValue(_ attribute: String) throws -> AXValue {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard error == .success else { throw AXWindowError.read(attribute: attribute, error) }
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else {
            throw AXWindowError.unexpectedType(attribute: attribute)
        }
        // CF 型への as? は常に成功扱いで検査にならないので、CFGetTypeID で確かめたうえで as! にする
        return (value as! AXValue)  // swiftlint:disable:this force_cast
    }

    private func point(_ attribute: String) throws -> CGPoint {
        let value = try axValue(attribute)
        var point = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &point) else {
            throw AXWindowError.unexpectedType(attribute: attribute)
        }
        return point
    }

    private func size(_ attribute: String) throws -> CGSize {
        let value = try axValue(attribute)
        var size = CGSize.zero
        guard AXValueGetValue(value, .cgSize, &size) else {
            throw AXWindowError.unexpectedType(attribute: attribute)
        }
        return size
    }

    private func set(_ attribute: String, _ value: AXValue?) -> AXWindowError? {
        guard let value else { return nil }
        let error = AXUIElementSetAttributeValue(element, attribute as CFString, value)
        guard error != .success else { return nil }
        var settable = DarwinBoolean(false)
        let settableError = AXUIElementIsAttributeSettable(element, attribute as CFString, &settable)
        return .set(attribute: attribute, error, settable: settableError == .success ? settable.boolValue : nil)
    }
}
