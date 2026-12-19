import Foundation
import Testing

@testable import TinybarCore

@Suite struct QueryHistoryTests {
    @Test func newestFirst() {
        var history = QueryHistory()
        history.record("a", mode: "root", maxItems: 10)
        history.record("b", mode: "root", maxItems: 10)
        #expect(history.entries(for: "root") == ["b", "a"])
    }

    @Test func duplicateMovesToTop() {
        var history = QueryHistory()
        history.record("a", mode: "root", maxItems: 10)
        history.record("b", mode: "root", maxItems: 10)
        history.record("a", mode: "root", maxItems: 10)
        #expect(history.entries(for: "root") == ["a", "b"])
    }

    @Test func dropsOldestBeyondLimit() {
        var history = QueryHistory()
        for i in 0..<5 { history.record("\(i)", mode: "root", maxItems: 3) }
        #expect(history.entries(for: "root") == ["4", "3", "2"])
    }

    @Test func ignoresBlankQueries() {
        var history = QueryHistory()
        history.record("", mode: "root", maxItems: 10)
        history.record("  \n", mode: "root", maxItems: 10)
        #expect(history.entries(for: "root").isEmpty)
    }

    @Test func keepsModesSeparate() {
        var history = QueryHistory()
        history.record("0x10+1", mode: "python", maxItems: 10)
        history.record("safari", mode: "root", maxItems: 10)
        #expect(history.entries(for: "python") == ["0x10+1"])
        #expect(history.entries(for: "root") == ["safari"])
        #expect(history.entries(for: "snippets").isEmpty)
    }

    @Test func roundtripsJSON() throws {
        var history = QueryHistory()
        history.record("a", mode: "root", maxItems: 10)
        history.record("b", mode: "python", maxItems: 10)
        let decoded = try JSONDecoder().decode(QueryHistory.self, from: try JSONEncoder().encode(history))
        #expect(decoded == history)
    }
}
