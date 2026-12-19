import Foundation

public struct ClipboardItem: Codable, Hashable, Sendable {
    public var text: String
    public var copiedAt: Date

    public init(text: String, copiedAt: Date) {
        self.text = text
        self.copiedAt = copiedAt
    }
}

public struct ClipboardHistory: Codable, Equatable, Sendable {
    public private(set) var items: [ClipboardItem]

    /// 履歴に入れる 1 件の上限(UTF-8 のバイト数)。これを超えるコピーは履歴に入れない。
    /// 履歴は丸ごとメモリに持ち、保存のたびに全件を JSON にして暗号化するので、巨大な 1 件が残ると以後のコピーごとに効く
    public static let maxTextBytes = 1024 * 1024

    public static func accepts(_ text: String) -> Bool {
        text.utf8.count <= maxTextBytes
    }

    public init(items: [ClipboardItem] = []) {
        self.items = items
    }

    public mutating func insert(_ text: String, maxItems: Int, at date: Date = Date()) {
        items.removeAll { $0.text == text }
        items.insert(ClipboardItem(text: text, copiedAt: date), at: 0)
        trim(to: maxItems)
    }

    public mutating func remove(_ text: String) {
        items.removeAll { $0.text == text }
    }

    /// メモリの履歴を先頭に、保存されていた履歴のうち重複しないものを後ろに繋ぐ
    public mutating func append(contentsOf older: ClipboardHistory, maxItems: Int) {
        let known = Set(items.map(\.text))
        items.append(contentsOf: older.items.filter { !known.contains($0.text) })
        trim(to: maxItems)
    }

    public mutating func trim(to maxItems: Int) {
        if items.count > maxItems {
            items.removeLast(items.count - maxItems)
        }
    }
}
