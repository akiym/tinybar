import Foundation

/// EncryptedStore が使う認証付き暗号。open は改竄や鍵違いで throw する
public protocol DataCipher: Sendable {
    func seal(_ plaintext: Data) throws -> Data
    func open(_ ciphertext: Data) throws -> Data
}

/// 先頭に magic を置き、残りを cipher で封じた 1 ファイル。読めなければ .bak に退避する
public struct EncryptedStore<Value: Codable>: PersistentStore {
    /// tinybar encrypted v1。方式を変えるときはここを変えて旧ファイルを退避させる
    static var magic: Data { Data("TBE1".utf8) }

    private struct BadMagic: Error {}

    public let url: URL
    private let cipher: any DataCipher

    public init(url: URL, cipher: any DataCipher) {
        self.url = url
        self.cipher = cipher
    }

    public func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            guard data.starts(with: Self.magic) else { throw BadMagic() }
            let plaintext = try cipher.open(Data(data.dropFirst(Self.magic.count)))
            return try StoreFile.decode(Value.self, from: plaintext)
        } catch {
            StoreFile.quarantine(url)
            return nil
        }
    }

    public func save(_ value: Value) throws {
        var data = Self.magic
        data.append(try cipher.seal(StoreFile.encode(value)))
        try StoreFile.write(data, to: url)
        // 同一ユーザーのプロセスには効かないが、共有マシン向けの最低限の衛生
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
