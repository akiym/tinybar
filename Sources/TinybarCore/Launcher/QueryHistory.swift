import Foundation

/// ランチャーで実行した入力の履歴。モードごとに新しい順で持つ
public struct QueryHistory: Codable, Equatable, Sendable {
    public private(set) var entries: [String: [String]]

    public init(entries: [String: [String]] = [:]) {
        self.entries = entries
    }

    public func entries(for mode: String) -> [String] {
        entries[mode] ?? []
    }

    public mutating func removeAll(mode: String) {
        entries[mode] = nil
    }

    public mutating func record(_ query: String, mode: String, maxItems: Int) {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var list = entries(for: mode)
        list.removeAll { $0 == query }
        list.insert(query, at: 0)
        if list.count > maxItems {
            list.removeLast(list.count - maxItems)
        }
        entries[mode] = list
    }
}
