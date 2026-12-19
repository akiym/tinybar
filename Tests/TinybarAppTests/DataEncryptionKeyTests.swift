import Foundation
import Testing
import TinybarCore

@testable import tinybar

@Suite(.timeLimit(.minutes(1))) struct DataEncryptionKeyTests {
    private func makeStore() -> KeychainStore {
        // 本物の service を汚さないよう、毎回別の service 名を使う
        KeychainStore(service: "com.akiym.tinybar.tests.data.\(UUID().uuidString)")
    }

    @Test func generatesOnceAndReusesTheSameKey() async throws {
        let keychain = makeStore()
        defer { try? keychain.delete(DataEncryptionKey.account) }
        let first = try DataEncryptionKey.load(from: keychain)
        let second = try DataEncryptionKey.load(from: keychain)
        let sealed = try first.cipher.seal(Data("x".utf8))
        #expect(try second.cipher.open(sealed) == Data("x".utf8))
        #expect(first.created)
        #expect(!second.created)
        #expect(try keychain.list() == [DataEncryptionKey.account])
    }

    @Test func invalidStoredValueThrowsWithoutReplacing() async throws {
        let keychain = makeStore()
        defer { try? keychain.delete(DataEncryptionKey.account) }
        for value in ["not base64!", Data(repeating: 1, count: 16).base64EncodedString()] {
            try keychain.set(DataEncryptionKey.account, value: value)
            #expect(throws: DataEncryptionKeyError.self) { try DataEncryptionKey.load(from: keychain) }
            #expect(try keychain.get(DataEncryptionKey.account) == value)
        }
    }
}
