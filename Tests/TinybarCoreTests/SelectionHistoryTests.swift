import Foundation
import Testing

@testable import TinybarCore

@Suite struct SelectionHistoryTests {
    @Test func exactQueryReturnsNewestFirst() {
        var history = SelectionHistory()
        history.record(query: "system", item: "app:/Applications/System Settings.app", maxItems: 10)
        history.record(query: "system", item: "app:/Applications/System Information.app", maxItems: 10)
        #expect(
            history.preferredItems(for: "system") == [
                "app:/Applications/System Information.app",
                "app:/Applications/System Settings.app",
            ])
    }

    @Test func normalizesQueryCaseAndWhitespace() {
        var history = SelectionHistory()
        history.record(query: " System ", item: "a", maxItems: 10)
        #expect(history.preferredItems(for: "system") == ["a"])
        #expect(history.preferredItems(for: "SYSTEM  ") == ["a"])
    }

    @Test func prefixOfLearnedQueryRanksAfterExactMatches() {
        var history = SelectionHistory()
        history.record(query: "sys", item: "safari", maxItems: 10)
        history.record(query: "system", item: "settings", maxItems: 10)
        // settings の方が新しいが、sys と完全一致する safari が先
        #expect(history.preferredItems(for: "sys") == ["safari", "settings"])
        #expect(history.preferredItems(for: "syst") == ["settings"])
        #expect(history.preferredItems(for: "system") == ["settings"])
    }

    @Test func unrelatedQueryYieldsNothing() {
        var history = SelectionHistory()
        history.record(query: "system", item: "settings", maxItems: 10)
        #expect(history.preferredItems(for: "systems") == [])
        #expect(history.preferredItems(for: "safari") == [])
        #expect(history.preferredItems(for: "") == [])
    }

    @Test func sameItemAppearsOnceEvenWhenLearnedForSeveralQueries() {
        var history = SelectionHistory()
        history.record(query: "system", item: "settings", maxItems: 10)
        history.record(query: "sys", item: "settings", maxItems: 10)
        #expect(history.preferredItems(for: "sys") == ["settings"])
    }

    @Test func repeatedPairMovesToTop() {
        var history = SelectionHistory()
        history.record(query: "system", item: "a", maxItems: 10)
        history.record(query: "system", item: "b", maxItems: 10)
        history.record(query: "system", item: "a", maxItems: 10)
        #expect(history.preferredItems(for: "system") == ["a", "b"])
        #expect(history.entries.count == 2)
    }

    @Test func dropsOldestBeyondLimit() {
        var history = SelectionHistory()
        for i in 0..<5 { history.record(query: "q", item: "\(i)", maxItems: 3) }
        #expect(history.preferredItems(for: "q") == ["4", "3", "2"])
    }

    @Test func ignoresBlankQueries() {
        var history = SelectionHistory()
        history.record(query: "  ", item: "a", maxItems: 10)
        #expect(history.entries.isEmpty)
    }

    @Test func roundtripsJSON() throws {
        var history = SelectionHistory()
        history.record(query: "system", item: "a", maxItems: 10)
        history.record(query: "saf", item: "b", maxItems: 10)
        let decoded = try JSONDecoder().decode(SelectionHistory.self, from: try JSONEncoder().encode(history))
        #expect(decoded == history)
    }
}
