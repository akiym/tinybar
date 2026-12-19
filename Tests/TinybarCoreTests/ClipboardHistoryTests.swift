import Foundation
import Testing

@testable import TinybarCore

@Suite struct ClipboardHistoryTests {
    let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func newestFirst() {
        var history = ClipboardHistory()
        history.insert("a", maxItems: 10, at: t0)
        history.insert("b", maxItems: 10, at: t0.addingTimeInterval(1))
        #expect(history.items.map(\.text) == ["b", "a"])
    }

    @Test func duplicateMovesToTopWithNewDate() {
        var history = ClipboardHistory()
        history.insert("a", maxItems: 10, at: t0)
        history.insert("b", maxItems: 10, at: t0.addingTimeInterval(1))
        history.insert("a", maxItems: 10, at: t0.addingTimeInterval(2))
        #expect(history.items.map(\.text) == ["a", "b"])
        #expect(history.items[0].copiedAt == t0.addingTimeInterval(2))
        #expect(history.items.count == 2)
    }

    @Test func dropsOldestBeyondLimit() {
        var history = ClipboardHistory()
        for i in 0..<5 { history.insert("\(i)", maxItems: 3, at: t0.addingTimeInterval(Double(i))) }
        #expect(history.items.map(\.text) == ["4", "3", "2"])
    }

    @Test func trimAfterLimitShrinks() {
        var history = ClipboardHistory()
        for i in 0..<5 { history.insert("\(i)", maxItems: 10, at: t0) }
        history.trim(to: 2)
        #expect(history.items.map(\.text) == ["4", "3"])
        history.trim(to: 10)
        #expect(history.items.count == 2)
    }

    @Test func removeDropsOnlyMatchingText() {
        var history = ClipboardHistory()
        history.insert("a", maxItems: 10, at: t0)
        history.insert("b", maxItems: 10, at: t0.addingTimeInterval(1))
        history.insert("c", maxItems: 10, at: t0.addingTimeInterval(2))
        history.remove("b")
        #expect(history.items.map(\.text) == ["c", "a"])
    }

    @Test func removeMissingTextIsNoop() {
        var history = ClipboardHistory()
        history.insert("a", maxItems: 10, at: t0)
        history.remove("zzz")
        #expect(history.items.map(\.text) == ["a"])
    }

    // source を記録していた頃の履歴ファイルもそのまま読める
    @Test func ignoresLegacySourceField() throws {
        let json = #"{"items":[{"text":"a","copiedAt":"1970-01-01T00:16:40Z","source":"com.apple.Finder"}]}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ClipboardHistory.self, from: Data(json.utf8))
        #expect(decoded.items == [ClipboardItem(text: "a", copiedAt: t0)])
    }

    @Test func codableRoundTrip() throws {
        var history = ClipboardHistory()
        history.insert("hello\nworld", maxItems: 10, at: t0)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ClipboardHistory.self, from: try encoder.encode(history))
        #expect(decoded == history)
    }

    @Test func appendKeepsNewerFirstAndSkipsDuplicates() {
        var memory = ClipboardHistory()
        memory.insert("new", maxItems: 10, at: t0.addingTimeInterval(10))
        memory.insert("shared", maxItems: 10, at: t0.addingTimeInterval(11))
        var saved = ClipboardHistory()
        saved.insert("old", maxItems: 10, at: t0)
        saved.insert("shared", maxItems: 10, at: t0.addingTimeInterval(1))
        memory.append(contentsOf: saved, maxItems: 10)
        #expect(memory.items.map(\.text) == ["shared", "new", "old"])
        #expect(memory.items[0].copiedAt == t0.addingTimeInterval(11))
    }

    @Test func appendTrimsToLimit() {
        var memory = ClipboardHistory()
        memory.insert("a", maxItems: 10, at: t0)
        var saved = ClipboardHistory()
        for i in 0..<5 { saved.insert("\(i)", maxItems: 10, at: t0.addingTimeInterval(Double(i))) }
        memory.append(contentsOf: saved, maxItems: 3)
        #expect(memory.items.map(\.text) == ["a", "4", "3"])
    }

    @Test func appendToEmptyTakesEverything() {
        var memory = ClipboardHistory()
        var saved = ClipboardHistory()
        saved.insert("x", maxItems: 10, at: t0)
        memory.append(contentsOf: saved, maxItems: 10)
        #expect(memory == saved)
    }

    @Test func acceptsTextUpToTheByteLimit() {
        #expect(ClipboardHistory.accepts(String(repeating: "a", count: ClipboardHistory.maxTextBytes)))
        #expect(!ClipboardHistory.accepts(String(repeating: "a", count: ClipboardHistory.maxTextBytes + 1)))
        // 文字数ではなく UTF-8 のバイト数で数える
        #expect(!ClipboardHistory.accepts(String(repeating: "あ", count: ClipboardHistory.maxTextBytes / 2)))
    }
}
