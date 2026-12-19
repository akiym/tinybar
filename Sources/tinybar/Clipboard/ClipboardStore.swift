import Foundation
import TinybarCore
import os

@MainActor
final class ClipboardStore {
    private let logger = Logger(category: "clipboard")
    private var history = ClipboardHistory()
    private var maxItems: Int
    // 連続コピーで毎回書かないよう 1 秒まとめる
    private let saveDebouncer = Debouncer(delay: .seconds(1))

    /// nil ならメモリだけ。差し替えると保存済みの履歴を後ろに繋いで即保存する
    var store: (any PersistentStore<ClipboardHistory>)? {
        didSet { attachStore() }
    }

    var isPersistent: Bool { store != nil }

    init(store: (any PersistentStore<ClipboardHistory>)?, maxItems: Int) {
        self.maxItems = maxItems
        self.store = store
        attachStore()
    }

    var items: [ClipboardItem] { history.items }

    func insert(_ text: String) {
        history.insert(text, maxItems: maxItems)
        scheduleSave()
    }

    func remove(_ item: ClipboardItem) {
        history.remove(item.text)
        scheduleSave()
    }

    func applyMaxItems(_ maxItems: Int) {
        self.maxItems = maxItems
        history.trim(to: maxItems)
        scheduleSave()
    }

    func save() {
        saveDebouncer.cancel()
        guard let store else { return }
        do {
            try store.save(history)
        } catch {
            logger.error("Failed to save clipboard history", error)
        }
    }

    private func attachStore() {
        guard let store else {
            saveDebouncer.cancel()
            return
        }
        if let saved = store.load() {
            history.append(contentsOf: saved, maxItems: maxItems)
        }
        save()
    }

    private func scheduleSave() {
        saveDebouncer.schedule { [weak self] in self?.save() }
    }
}
