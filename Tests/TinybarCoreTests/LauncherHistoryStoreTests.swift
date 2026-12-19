import Foundation
import Testing

@testable import TinybarCore

@MainActor
@Suite struct LauncherHistoryStoreTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "tinybar-history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func queryHistoryPersistsAcrossInstances() throws {
        let url = try temporaryDirectory().appending(path: "query_history.json")
        let store = QueryHistoryStore(store: JSONStore(url: url))
        store.record("first", mode: .root)
        store.record("second", mode: .root)
        store.record("x", mode: .python)
        let reloaded = QueryHistoryStore(store: JSONStore(url: url))
        #expect(reloaded.entries(for: .root) == ["second", "first"])
        #expect(reloaded.entries(for: .python) == ["x"])
    }

    @Test func convertQueriesStayInMemory() throws {
        let url = try temporaryDirectory().appending(path: "query_history.json")
        let store = QueryHistoryStore(store: JSONStore(url: url))
        store.record("eyJ.secret", mode: .convert)
        #expect(store.entries(for: .convert) == ["eyJ.secret"])
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(QueryHistoryStore(store: JSONStore(url: url)).entries(for: .convert).isEmpty)
    }

    @Test func convertQueriesSavedByOlderVersionsAreRemoved() throws {
        let url = try temporaryDirectory().appending(path: "query_history.json")
        try JSONStore(url: url).save(QueryHistory(entries: ["convert": ["eyJ.secret"], "root": ["saf"]]))
        let store = QueryHistoryStore(store: JSONStore(url: url))
        #expect(store.entries(for: .convert).isEmpty)
        #expect(JSONStore<QueryHistory>(url: url).load() == QueryHistory(entries: ["root": ["saf"]]))
    }

    @Test func selectionHistoryPersistsAcrossInstances() throws {
        let url = try temporaryDirectory().appending(path: "selection_history.json")
        let store = SelectionHistoryStore(store: JSONStore(url: url))
        store.record(query: "saf", item: "app:/Applications/Safari.app")
        let reloaded = SelectionHistoryStore(store: JSONStore(url: url))
        #expect(reloaded.preferredItems(for: "saf") == ["app:/Applications/Safari.app"])
    }

    // 親がファイルなのでディレクトリを作れず保存に失敗する。中身が変わらない 2 回目は保存しにいかない
    @Test func saveFailureIsReportedOnce() throws {
        let directory = try temporaryDirectory()
        let blocker = directory.appending(path: "blocker")
        try Data().write(to: blocker)
        let store = QueryHistoryStore(store: JSONStore(url: blocker.appending(path: "query_history.json")))
        var errors = 0
        store.onSaveError = { _ in errors += 1 }
        store.record("same", mode: .root)
        store.record("same", mode: .root)
        #expect(errors == 1)
        #expect(store.entries(for: .root) == ["same"])

        let selection = SelectionHistoryStore(store: JSONStore(url: blocker.appending(path: "selection_history.json")))
        var selectionErrors = 0
        selection.onSaveError = { _ in selectionErrors += 1 }
        selection.record(query: "q", item: "command:python")
        selection.record(query: "q", item: "command:python")
        #expect(selectionErrors == 1)
    }

    @Test func historiesWorkThroughEncryptedStore() throws {
        let directory = try temporaryDirectory()
        let queryURL = directory.appending(path: "query_history.enc")
        let query = QueryHistoryStore(store: EncryptedStore<QueryHistory>(url: queryURL, cipher: FakeCipher()))
        query.record("secret query", mode: .root)
        let reloadedQuery = QueryHistoryStore(store: EncryptedStore<QueryHistory>(url: queryURL, cipher: FakeCipher()))
        #expect(reloadedQuery.entries(for: .root) == ["secret query"])
        #expect(!String(decoding: try Data(contentsOf: queryURL), as: UTF8.self).contains("secret query"))

        let selectionURL = directory.appending(path: "selection_history.enc")
        let selection = SelectionHistoryStore(
            store: EncryptedStore<SelectionHistory>(url: selectionURL, cipher: FakeCipher()))
        selection.record(query: "saf", item: "app:/Applications/Safari.app")
        let reloadedSelection = SelectionHistoryStore(
            store: EncryptedStore<SelectionHistory>(url: selectionURL, cipher: FakeCipher()))
        #expect(reloadedSelection.preferredItems(for: "saf") == ["app:/Applications/Safari.app"])
    }

    @Test func memoryOnlyStoresKeepHistoryWithoutWriting() {
        var errors = 0
        let query = QueryHistoryStore(store: nil)
        query.onSaveError = { _ in errors += 1 }
        query.record("q", mode: .root)
        #expect(query.entries(for: .root) == ["q"])

        let selection = SelectionHistoryStore(store: nil)
        selection.onSaveError = { _ in errors += 1 }
        selection.record(query: "q", item: "command:python")
        #expect(selection.preferredItems(for: "q") == ["command:python"])
        #expect(errors == 0)
    }
}
