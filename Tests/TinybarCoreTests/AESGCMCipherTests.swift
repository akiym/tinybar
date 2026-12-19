#if canImport(CryptoKit)
import Foundation
import Testing
@testable import TinybarCore

@Suite struct AESGCMCipherTests {
    @Test func roundTrip() throws {
        let cipher = try #require(AESGCMCipher(keyData: AESGCMCipher.generateKeyData()))
        let plaintext = Data("hello".utf8)
        #expect(try cipher.open(cipher.seal(plaintext)) == plaintext)
    }

    @Test func sealUsesFreshNonce() throws {
        let cipher = try #require(AESGCMCipher(keyData: AESGCMCipher.generateKeyData()))
        let plaintext = Data("same".utf8)
        #expect(try cipher.seal(plaintext) != cipher.seal(plaintext))
    }

    @Test func wrongKeyFails() throws {
        let a = try #require(AESGCMCipher(keyData: AESGCMCipher.generateKeyData()))
        let b = try #require(AESGCMCipher(keyData: AESGCMCipher.generateKeyData()))
        let sealed = try a.seal(Data("x".utf8))
        #expect(throws: (any Error).self) { try b.open(sealed) }
    }

    @Test func tamperedCiphertextFails() throws {
        let cipher = try #require(AESGCMCipher(keyData: AESGCMCipher.generateKeyData()))
        var sealed = try cipher.seal(Data("x".utf8))
        sealed[sealed.count - 1] ^= 0xFF
        #expect(throws: (any Error).self) { try cipher.open(sealed) }
    }

    @Test func keyMustBe32Bytes() {
        #expect(AESGCMCipher.generateKeyData().count == 32)
        #expect(AESGCMCipher.generateKeyData() != AESGCMCipher.generateKeyData())
        #expect(AESGCMCipher(keyData: Data(repeating: 0, count: 16)) == nil)
        #expect(AESGCMCipher(keyData: Data(repeating: 0, count: 32)) != nil)
    }
}
#endif
