import Foundation

/// 暗号化して置く 1 種類のデータ。暗号化する前の版が書いた平文の JSON も同じ名前で隣に置かれる
public struct DataFile: Sendable {
    public let url: URL
    /// 起動時に取り込んで消す平文
    public let legacyURL: URL

    public init(directory: URL, name: String) {
        url = directory.appending(path: name + ".enc")
        legacyURL = directory.appending(path: name + ".json")
    }

    /// 退避した .bak も含めて、このデータを消すときに消す対象
    public var allURLs: [URL] {
        [url, StoreFile.backupURL(for: url), legacyURL, StoreFile.backupURL(for: legacyURL)]
    }

    /// allURLs のうち残っているものを消す。1 つ消せなくても残りは消し、消せなかったものを返す
    public func removeAll() -> [(url: URL, error: any Error)] {
        let fm = FileManager.default
        var failures: [(url: URL, error: any Error)] = []
        for target in allURLs where fm.fileExists(atPath: target.path) {
            do {
                try fm.removeItem(at: target)
            } catch {
                failures.append((target, error))
            }
        }
        return failures
    }
}
