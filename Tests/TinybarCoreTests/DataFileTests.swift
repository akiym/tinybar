import Foundation
import Testing

@testable import TinybarCore

@Suite struct DataFileTests {
    private let fm = FileManager.default
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "tinybar-datafile-\(UUID().uuidString)")

    private func touch(_ urls: [URL]) throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for url in urls {
            try Data("x".utf8).write(to: url)
        }
    }

    @Test func namesEncryptedLegacyAndBackups() {
        let file = DataFile(directory: directory, name: "clipboard")
        #expect(file.url.lastPathComponent == "clipboard.enc")
        #expect(file.legacyURL.lastPathComponent == "clipboard.json")
        #expect(
            file.allURLs.map(\.lastPathComponent) == [
                "clipboard.enc", "clipboard.enc.bak", "clipboard.json", "clipboard.json.bak",
            ])
    }

    @Test func removeAllDeletesOnlyThisData() throws {
        defer { try? fm.removeItem(at: directory) }
        let file = DataFile(directory: directory, name: "clipboard")
        let other = DataFile(directory: directory, name: "query_history")
        try touch(file.allURLs + [other.url])
        #expect(file.removeAll().isEmpty)
        #expect(file.allURLs.allSatisfy { !fm.fileExists(atPath: $0.path) })
        #expect(fm.fileExists(atPath: other.url.path))
    }

    @Test func removeAllIgnoresMissingFiles() throws {
        defer { try? fm.removeItem(at: directory) }
        let file = DataFile(directory: directory, name: "clipboard")
        try touch([file.legacyURL])
        #expect(file.removeAll().isEmpty)
        #expect(!fm.fileExists(atPath: file.legacyURL.path))
        #expect(DataFile(directory: directory.appendingPathComponent("missing"), name: "clipboard").removeAll().isEmpty)
    }

    // 読めずに退避された暗号化ファイルも persist = false の削除で一緒に消えるよう、退避先の名前が allURLs と揃っていること
    @Test func quarantinedBackupIsRemovedToo() throws {
        defer { try? fm.removeItem(at: directory) }
        let file = DataFile(directory: directory, name: "clipboard")
        try touch([])
        try Data("TBE1garbage".utf8).write(to: file.url)
        #expect(EncryptedStore<ClipboardHistory>(url: file.url, cipher: FakeCipher()).load() == nil)
        let leftovers = file.allURLs.filter { fm.fileExists(atPath: $0.path) }
        try #require(leftovers.map(\.lastPathComponent) == ["clipboard.enc.bak"])
        #expect(file.removeAll().isEmpty)
        #expect(!fm.fileExists(atPath: leftovers[0].path))
    }
}
