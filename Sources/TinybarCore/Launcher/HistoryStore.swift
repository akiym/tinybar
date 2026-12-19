/// 履歴 1 種類をメモリに持ち、中身が変わったときだけ store に書く
@MainActor
public final class HistoryStore<History: Codable & Equatable> {
    private let store: (any PersistentStore<History>)?
    private(set) var history: History
    /// ディスクに書かない分。History が QueryHistory のときだけ使う
    private var volatile = QueryHistory()
    /// 保存に失敗したときに呼ぶ。Core は os.Logger を使えないので、記録は呼び出し側に任せる
    public var onSaveError: (Error) -> Void = { _ in }

    /// store が nil ならメモリだけ(鍵が取れなかった起動)
    init(store: (any PersistentStore<History>)?, empty: History) {
        self.store = store
        history = store?.load() ?? empty
    }

    func update(_ body: (inout History) -> Void) {
        let before = history
        body(&history)
        guard history != before, let store else { return }
        do {
            try store.save(history)
        } catch {
            onSaveError(error)
        }
    }
}

public typealias QueryHistoryStore = HistoryStore<QueryHistory>

extension HistoryStore where History == QueryHistory {
    public static var maxItemsPerMode: Int { 50 }

    public convenience init(store: (any PersistentStore<QueryHistory>)?) {
        self.init(store: store, empty: QueryHistory())
        // 以前の版はどのモードもディスクに書いていたので、残っていれば消す
        update { history in
            for mode in LauncherMode.allCases where !mode.persistsQueryHistory {
                history.removeAll(mode: mode.rawValue)
            }
        }
    }

    public func entries(for mode: LauncherMode) -> [String] {
        (mode.persistsQueryHistory ? history : volatile).entries(for: mode.rawValue)
    }

    public func record(_ query: String, mode: LauncherMode) {
        guard mode.persistsQueryHistory else {
            volatile.record(query, mode: mode.rawValue, maxItems: Self.maxItemsPerMode)
            return
        }
        update { $0.record(query, mode: mode.rawValue, maxItems: Self.maxItemsPerMode) }
    }
}

public typealias SelectionHistoryStore = HistoryStore<SelectionHistory>

extension HistoryStore where History == SelectionHistory {
    public static var maxItems: Int { 200 }

    public convenience init(store: (any PersistentStore<SelectionHistory>)?) {
        self.init(store: store, empty: SelectionHistory())
    }

    public func preferredItems(for query: String) -> [String] {
        history.preferredItems(for: query)
    }

    public func record(query: String, item: String) {
        update { $0.record(query: query, item: item, maxItems: Self.maxItems) }
    }
}
