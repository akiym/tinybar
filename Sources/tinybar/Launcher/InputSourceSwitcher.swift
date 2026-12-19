import Carbon.HIToolbox
import Foundation
import os

/// ランチャーを開いている間だけ入力ソース(IME)を切り替え、閉じたら元に戻す。
/// 入力ソースの選択はユーザー全体に効くので、非アクティブ化パネルの tinybar から選んでも前面アプリに反映される
@MainActor
final class InputSourceSwitcher {
    private static let logger = Logger(category: "input-source")
    private var previous: TISInputSource?

    /// 現在の入力ソースを覚えてから id のものに切り替える。既に id が選ばれていれば何もしない
    func activate(id: String) {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return }
        if Self.property(current, kTISPropertyInputSourceID) == id {
            previous = nil
            return
        }
        guard let target = Self.find(id: id) else {
            Self.logger.error("Input source not found: \(id, privacy: .public)")
            return
        }
        let status = TISSelectInputSource(target)
        if status != noErr {
            Self.logger.error("Failed to select input source: \(id, privacy: .public) (\(status))")
            return
        }
        previous = current
    }

    func restore() {
        guard let previous else { return }
        self.previous = nil
        let status = TISSelectInputSource(previous)
        if status != noErr {
            Self.logger.error("Failed to restore input source (\(status))")
        }
    }

    /// 有効化されていて選べる入力ソースの中から id のものを探す
    static func find(id: String) -> TISInputSource? {
        enabledSources().first { property($0, kTISPropertyInputSourceID) == id }
    }

    /// 有効化されていて選べるキーボード入力ソースの ID。設定の間違いを伝えるときの候補一覧に使う
    static func enabledSourceIDs() -> [String] {
        enabledSources().compactMap { property($0, kTISPropertyInputSourceID) }
    }

    private static func enabledSources() -> [TISInputSource] {
        // includeAllInstalled = false で有効化済みのものだけになる
        guard let list = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        return list.filter {
            property($0, kTISPropertyInputSourceCategory) == (kTISCategoryKeyboardInputSource as String)
                && flag($0, kTISPropertyInputSourceIsSelectCapable)
        }
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    private static func flag(_ source: TISInputSource, _ key: CFString) -> Bool {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(pointer).takeUnretainedValue())
    }
}
