import Foundation

/// ランチャーでどの入力に対してどの候補を選んだかの履歴。新しい順で持つ
public struct SelectionHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public let query: String
        public let item: String

        public init(query: String, item: String) {
            self.query = query
            self.item = item
        }
    }

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public mutating func record(query: String, item: String, maxItems: Int) {
        let query = Self.normalize(query)
        guard !query.isEmpty else { return }
        let entry = Entry(query: query, item: item)
        entries.removeAll { $0 == entry }
        entries.insert(entry, at: 0)
        if entries.count > maxItems {
            entries.removeLast(entries.count - maxItems)
        }
    }

    /// 入力に対して優先したい候補のキー。完全一致で選んだものを新しい順、
    /// 続けてその入力から打ち足した入力で選んだもの(`sys` に対する `system` など)を新しい順に返す
    public func preferredItems(for query: String) -> [String] {
        let query = Self.normalize(query)
        guard !query.isEmpty else { return [] }
        var seen = Set<String>()
        let exact = entries.filter { $0.query == query }
        let extended = entries.filter { $0.query != query && $0.query.hasPrefix(query) }
        return (exact + extended).compactMap { seen.insert($0.item).inserted ? $0.item : nil }
    }

    private static func normalize(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
