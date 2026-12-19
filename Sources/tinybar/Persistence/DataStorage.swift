import Foundation
import TinybarCore
import os

/// clipboard 履歴・ランチャー履歴の暗号化ストアを組み立てる。鍵は起動時に一度だけ読み、config の再読込では読み直さない
@MainActor
struct DataStorage {
    private static let logger = Logger(category: "app")
    /// nil ならこの起動は全ストアがメモリだけ
    private let cipher: AESGCMCipher?

    /// 取れなければアラートを出して鍵なしにする。平文で書く退路は作らない
    static func load() -> DataStorage {
        // 隔離中(e2e)は login keychain を触らない。再ビルド後に既存項目へのアクセス確認が出て main スレッドが止まるため。データが再起動をまたいで残る必要も無い
        if AppPaths.locations.isIsolated {
            return DataStorage(cipher: AESGCMCipher(keyData: AESGCMCipher.generateKeyData())!)
        }
        do {
            let key = try DataEncryptionKey.load(from: KeychainStore(service: AppPaths.locations.dataKeychainService))
            if key.created {
                warnAboutUnreadableEncryptedFiles()
            }
            return DataStorage(cipher: key.cipher)
        } catch {
            logger.error("Failed to load data encryption key", error)
            Alerts.show(
                title: "Data will not be saved",
                message:
                    "Failed to load the encryption key from Keychain: \(error)\n\nClipboard history and launcher history are kept in memory only until tinybar restarts. Previously saved data is not loaded and is left untouched on disk; restart tinybar after allowing Keychain access."
            )
            return DataStorage(cipher: nil)
        }
    }

    /// 鍵が無いのに暗号化ファイルが残っていると、新しい鍵では読めず .bak に退避される。黙って消えたように見えるので先に知らせる
    private static func warnAboutUnreadableEncryptedFiles() {
        let unreadable = AppPaths.dataFiles.map(\.url).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !unreadable.isEmpty else { return }
        let names = unreadable.map(\.lastPathComponent).joined(separator: ", ")
        logger.error(
            "Encryption key was missing from Keychain; existing encrypted files cannot be read: \(names, privacy: .public)"
        )
        Alerts.show(
            title: "Encrypted data cannot be read",
            message:
                "The encryption key was missing from Keychain, so a new one was created. These files were written with the old key and will be moved aside as .bak: \(names)"
        )
    }

    /// 暗号化ストアを組み立て、前の版が残した平文を取り込む。鍵が無ければ nil(メモリだけ)
    func makeStore<Value: Codable>(_ file: DataFile) -> (any PersistentStore<Value>)? {
        guard let cipher else { return nil }
        let store = EncryptedStore<Value>(url: file.url, cipher: cipher)
        do {
            try PlaintextMigration.migrate(legacy: JSONStore(url: file.legacyURL), into: store)
        } catch {
            Self.logger.error("Failed to migrate \(file.legacyURL.lastPathComponent)", error)
        }
        return store
    }
}
