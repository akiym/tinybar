import Foundation

public enum PlaintextMigration {
    /// 平文の JSON が残っていれば暗号化ストアへ移し、平文と .bak を消す。
    /// 暗号化ストアに既に中身があれば取り込み済みなので平文は読まずに消す。保存に失敗したら平文は残す
    public static func migrate<Value: Codable>(legacy: JSONStore<Value>, into store: some PersistentStore<Value>) throws
    {
        let fm = FileManager.default
        let leftovers = [legacy.url, StoreFile.backupURL(for: legacy.url)]
        guard leftovers.contains(where: { fm.fileExists(atPath: $0.path) }) else { return }
        if store.load() == nil, let value = legacy.load() {
            try store.save(value)
        }
        for url in leftovers where fm.fileExists(atPath: url.path) {
            try fm.removeItem(at: url)
        }
    }
}
