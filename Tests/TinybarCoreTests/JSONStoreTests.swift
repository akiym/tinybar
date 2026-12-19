import Foundation
import Testing

@testable import TinybarCore

@Suite struct JSONStoreTests {
    private struct Sample: Codable, Equatable {
        var text: String
        var count: Int?
    }

    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("tinybar-store-\(UUID().uuidString)")
            .appendingPathComponent("sample.json")
    }

    @Test func missingFileLoadsNil() {
        let store = JSONStore<Sample>(url: tempFile())
        #expect(store.load() == nil)
    }

    @Test func roundTripCreatesDirectories() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = JSONStore<Sample>(url: url)
        let state = Sample(text: "hi\nthere", count: 2)
        try store.save(state)
        #expect(store.load() == state)
    }

    @Test func corruptFileIsQuarantined() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{not json".write(to: url, atomically: true, encoding: .utf8)
        let store = JSONStore<Sample>(url: url)
        #expect(store.load() == nil)
        let backup = url.appendingPathExtension("bak")
        #expect(FileManager.default.fileExists(atPath: backup.path))
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try String(contentsOf: backup, encoding: .utf8) == "{not json")
    }

    @Test func clipboardHistoryDatesSurvive() throws {
        let url = tempFile().deletingLastPathComponent().appendingPathComponent("clipboard.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = JSONStore<ClipboardHistory>(url: url)
        var history = ClipboardHistory()
        history.insert("x", maxItems: 5, at: Date(timeIntervalSince1970: 1_700_000_000))
        try store.save(history)
        #expect(store.load() == history)
    }

    @Test func jsonStoreWorksThroughProtocol() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store: any PersistentStore<Sample> = JSONStore<Sample>(url: url)
        try store.save(Sample(text: "p", count: nil))
        #expect(store.load()?.text == "p")
    }
}
