import Foundation
import TinybarCore

struct DataEncryptionKeyError: Error, CustomStringConvertible {
    let description: String
}

/// clipboard 履歴・ランチャー履歴を暗号化する共通の鍵。login keychain に base64 で置き、無ければ生成する
enum DataEncryptionKey {
    static let account = "data_key"

    struct Loaded {
        let cipher: AESGCMCipher
        /// Keychain に無くて今作った。既存の暗号化ファイルがあれば新しい鍵では読めない
        let created: Bool
    }

    static func load(from keychain: KeychainStore) throws -> Loaded {
        if let stored = try keychain.get(account) {
            // 壊れた鍵を黙って作り直すと、既存のデータが読めなくなったことが隠れる
            guard let data = Data(base64Encoded: stored), let cipher = AESGCMCipher(keyData: data) else {
                throw DataEncryptionKeyError(
                    description:
                        "Keychain item \(account) in \(keychain.service) is not a valid key; delete it in Keychain Access to start over"
                )
            }
            return Loaded(cipher: cipher, created: false)
        }
        let data = AESGCMCipher.generateKeyData()
        try keychain.set(account, value: data.base64EncodedString())
        return Loaded(cipher: AESGCMCipher(keyData: data)!, created: true)
    }
}
