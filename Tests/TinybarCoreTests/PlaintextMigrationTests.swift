import Foundation
import Testing

@testable import TinybarCore

@Suite struct PlaintextMigrationTests {
    private let fm = FileManager.default
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "tinybar-migrate-\(UUID().uuidString)")

    private var legacy: JSONStore<ClipboardHistory> {
        JSONStore(url: directory.appendingPathComponent("clipboard.json"))
    }
    private var encrypted: EncryptedStore<ClipboardHistory> {
        EncryptedStore(url: directory.appendingPathComponent("clipboard.enc"), cipher: FakeCipher())
    }

    private func history(_ texts: String...) -> ClipboardHistory {
        var history = ClipboardHistory()
        for (i, text) in texts.enumerated() {
            history.insert(text, maxItems: 100, at: Date(timeIntervalSince1970: 1_700_000_000 + Double(i)))
        }
        return history
    }

    private func exists(_ name: String) -> Bool {
        fm.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    @Test func migratesWhenEncryptedMissing() throws {
        defer { try? fm.removeItem(at: directory) }
        try legacy.save(history("a", "b"))
        try PlaintextMigration.migrate(legacy: legacy, into: encrypted)
        #expect(encrypted.load() == history("a", "b"))
        #expect(!exists("clipboard.json"))
        #expect(!exists("clipboard.json.bak"))
    }

    @Test func migratesWhenEncryptedIsCorrupt() throws {
        defer { try? fm.removeItem(at: directory) }
        try legacy.save(history("a"))
        try Data("TBE1garbage".utf8).write(to: directory.appendingPathComponent("clipboard.enc"))
        try PlaintextMigration.migrate(legacy: legacy, into: encrypted)
        #expect(encrypted.load() == history("a"))
        #expect(exists("clipboard.enc.bak"))
        #expect(!exists("clipboard.json"))
    }

    @Test func keepsEncryptedAndDiscardsLegacyWhenBothExist() throws {
        defer { try? fm.removeItem(at: directory) }
        try encrypted.save(history("kept"))
        try legacy.save(history("stale"))
        try PlaintextMigration.migrate(legacy: legacy, into: encrypted)
        #expect(encrypted.load() == history("kept"))
        #expect(!exists("clipboard.json"))
    }

    @Test func nothingToMigrateLeavesStoreUntouched() throws {
        defer { try? fm.removeItem(at: directory) }
        try PlaintextMigration.migrate(legacy: legacy, into: encrypted)
        #expect(!exists("clipboard.enc"))
        #expect(!fm.fileExists(atPath: directory.path))
    }

    @Test func corruptLegacyAndItsBackupAreRemoved() throws {
        defer { try? fm.removeItem(at: directory) }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try "{not json".write(to: directory.appendingPathComponent("clipboard.json"), atomically: true, encoding: .utf8)
        try "old".write(to: directory.appendingPathComponent("clipboard.json.bak"), atomically: true, encoding: .utf8)
        try PlaintextMigration.migrate(legacy: legacy, into: encrypted)
        #expect(!exists("clipboard.json"))
        #expect(!exists("clipboard.json.bak"))
        #expect(!exists("clipboard.enc"))
    }

    @Test func saveFailureKeepsLegacy() throws {
        defer { try? fm.removeItem(at: directory) }
        struct FailingStore: PersistentStore {
            struct Failure: Error {}
            func load() -> ClipboardHistory? { nil }
            func save(_ value: ClipboardHistory) throws { throw Failure() }
        }
        try legacy.save(history("a"))
        #expect(throws: FailingStore.Failure.self) {
            try PlaintextMigration.migrate(legacy: legacy, into: FailingStore())
        }
        #expect(exists("clipboard.json"))
    }

    @Test func migratesOtherValueTypes() throws {
        defer { try? fm.removeItem(at: directory) }
        let legacyQueries = JSONStore<QueryHistory>(url: directory.appendingPathComponent("query_history.json"))
        let encryptedQueries = EncryptedStore<QueryHistory>(
            url: directory.appendingPathComponent("query_history.enc"), cipher: FakeCipher())
        let queries = QueryHistory(entries: ["root": ["memo"]])
        try legacyQueries.save(queries)
        try PlaintextMigration.migrate(legacy: legacyQueries, into: encryptedQueries)
        #expect(encryptedQueries.load() == queries)
        #expect(!exists("query_history.json"))
        #expect(
            !String(
                decoding: try Data(contentsOf: directory.appendingPathComponent("query_history.enc")), as: UTF8.self
            )
            .contains("memo"))
    }
}
