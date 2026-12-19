import Foundation
import Testing

@testable import TinybarCore

@Suite struct EncryptedStoreTests {
    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("tinybar-enc-\(UUID().uuidString)")
            .appendingPathComponent("clipboard.enc")
    }

    private func history(_ texts: String...) -> ClipboardHistory {
        var history = ClipboardHistory()
        for (i, text) in texts.enumerated() {
            history.insert(text, maxItems: 100, at: Date(timeIntervalSince1970: 1_700_000_000 + Double(i)))
        }
        return history
    }

    @Test func missingFileLoadsNil() {
        let store = EncryptedStore<ClipboardHistory>(url: tempFile(), cipher: FakeCipher())
        #expect(store.load() == nil)
    }

    @Test func roundTripCreatesDirectories() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher())
        let saved = history("a", "b")
        try store.save(saved)
        #expect(store.load() == saved)
    }

    @Test func fileStartsWithMagicAndHidesPlaintext() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher())
        try store.save(history("secret-text"))
        let data = try Data(contentsOf: url)
        #expect(data.prefix(4) == Data("TBE1".utf8))
        #expect(!String(decoding: data, as: UTF8.self).contains("secret-text"))
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }

    @Test func plaintextJSONIsQuarantined() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{\"items\":[]}".write(to: url, atomically: true, encoding: .utf8)
        let store = EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher())
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
    }

    @Test func tamperedFileIsQuarantined() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher())
        try store.save(history("a"))
        var data = try Data(contentsOf: url)
        data.removeLast(FakeCipher.tag.count)
        try data.write(to: url)
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
    }

    @Test func wrongKeyIsQuarantined() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher(key: 0x5A)).save(history("a"))
        let other = EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher(key: 0x01))
        #expect(other.load() == nil)
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
    }

    @Test func truncatedFileIsQuarantined() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("TB".utf8).write(to: url)
        let store = EncryptedStore<ClipboardHistory>(url: url, cipher: FakeCipher())
        #expect(store.load() == nil)
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
    }
}
