import AppKit
import Carbon.HIToolbox
import TinybarCore

/// Carbon の RegisterEventHotKey を使う。Input Monitoring の許可なしに、他アプリがフォーカスを持っていても受け取れる
@MainActor
final class HotkeyManager {
    // EventHotKeyID の signature。このアプリのホットキーだと分かる 4 文字コードなら何でもよい
    private static let signature: OSType = 0x746E_7962  // "tnyb"

    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var registrations: [EventHotKeyRef] = []
    private var nextID: UInt32 = 1

    init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // AppDelegate がアプリの終了まで持ち続けるので、ハンドラは外さず self も retain しない
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, let userData else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                // Carbon のイベントハンドラはメインスレッドで呼ばれる
                MainActor.assumeIsolated {
                    manager.handle(id: hotKeyID.id)
                }
                return noErr
            }, 1, &eventType, userData, nil)
    }

    /// 他アプリが同じ組合せを握っているなど、登録できなければ false
    @discardableResult
    func register(_ combo: KeyCombo, handler: @escaping @MainActor () -> Void) -> Bool {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.key.code,
            Self.carbonModifiers(combo.modifiers),
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return false }
        registrations.append(ref)
        handlers[id] = handler
        return true
    }

    func unregisterAll() {
        for ref in registrations {
            UnregisterEventHotKey(ref)
        }
        registrations.removeAll()
        handlers.removeAll()
    }

    private func handle(id: UInt32) {
        handlers[id]?()
    }

    private static func carbonModifiers(_ modifiers: Set<KeyCombo.Modifier>) -> UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }
}
