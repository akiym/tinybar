import AppKit

/// メインメニューを持たない accessory アプリには Edit メニューが無く、Cmd+V などが届かないのでパネル側で標準の編集アクションに振り分ける
@MainActor
enum EditKeyEquivalents {
    static func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.subtracting(.shift) == .command,
            let key = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        let hasShift = flags.contains(.shift)
        let action: Selector
        switch key {
        case "x" where !hasShift: action = #selector(NSText.cut(_:))
        case "c" where !hasShift: action = #selector(NSText.copy(_:))
        case "v" where !hasShift: action = #selector(NSText.paste(_:))
        case "a" where !hasShift: action = #selector(NSText.selectAll(_:))
        case "z": action = hasShift ? Selector(("redo:")) : Selector(("undo:"))
        default: return false
        }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}
