import Foundation

/// 平文の JSON ファイルのストア。アプリでは、暗号化する前の版が書いたファイルを取り込む(PlaintextMigration)ときにだけ使う
public struct JSONStore<Value: Codable>: PersistentStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// ファイルが無ければ nil。壊れていれば .bak に退避して nil
    public func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try StoreFile.decode(Value.self, from: data)
        } catch {
            StoreFile.quarantine(url)
            return nil
        }
    }

    public func save(_ value: Value) throws {
        try StoreFile.write(StoreFile.encode(value), to: url)
    }
}
