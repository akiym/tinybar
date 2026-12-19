#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// AES-256-GCM。nonce は seal ごとに乱数で、combined 表現(nonce + 暗号文 + tag)をそのまま返す
public struct AESGCMCipher: DataCipher {
    public static let keySize = 32

    // SymmetricKey ではなく Data で持つ。Sendable を Data に任せるため
    private let keyData: Data

    /// 32 バイトでなければ nil
    public init?(keyData: Data) {
        guard keyData.count == Self.keySize else { return nil }
        self.keyData = keyData
    }

    public static func generateKeyData() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public func seal(_ plaintext: Data) throws -> Data {
        // nonce を省略すると 12 バイトの乱数になり、そのとき combined は常に non-nil
        try AES.GCM.seal(plaintext, using: SymmetricKey(data: keyData)).combined!
    }

    public func open(_ ciphertext: Data) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext), using: SymmetricKey(data: keyData))
    }
}
#endif
