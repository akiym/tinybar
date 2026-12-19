import Foundation

/// ファイル 1 つに Codable の値を丸ごと置くストア。JSONStore と EncryptedStore が従う
public protocol PersistentStore<Value>: Sendable {
    associatedtype Value: Codable
    /// ファイルが無ければ nil。壊れていれば退避して nil
    func load() -> Value?
    func save(_ value: Value) throws
}

/// JSON の形と壊れたファイルの扱いを JSONStore と EncryptedStore で揃える
enum StoreFile {
    static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    /// 壊れたファイルの退避先。データを消すときはこれも消す
    static func backupURL(for url: URL) -> URL {
        url.appendingPathExtension("bak")
    }

    /// 壊れたファイルを .bak に退避する。前の .bak は捨てる
    static func quarantine(_ url: URL) {
        let backup = backupURL(for: url)
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: url, to: backup)
    }

    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
