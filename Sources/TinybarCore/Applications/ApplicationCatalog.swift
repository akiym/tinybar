import Foundation

public struct ApplicationEntry: Hashable, Sendable, Codable {
    public let name: String
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

public enum ApplicationCatalog {
    /// 各ディレクトリを 2 階層まで走査する。/Applications/Utilities のような 1 段のサブフォルダを拾い、それより深くは見ない。
    /// excluding に含まれるパスとその配下はスキップする
    public static func scan(directories: [String], excluding: [String] = []) -> [ApplicationEntry] {
        let excluded = excluding.map(normalize)
        var seen = Set<String>()
        var entries: [ApplicationEntry] = []
        for directory in directories where !isExcluded(directory, excluded) {
            collect(in: directory, depth: 0, excluded: excluded, seen: &seen, entries: &entries)
        }
        return entries.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private static func normalize(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private static func isExcluded(_ path: String, _ excluded: [String]) -> Bool {
        let path = normalize(path)
        return excluded.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    private static func collect(
        in directory: String, depth: Int, excluded: [String], seen: inout Set<String>, entries: inout [ApplicationEntry]
    ) {
        let fm = FileManager.default
        guard depth <= 1, let names = try? fm.contentsOfDirectory(atPath: directory) else { return }
        for name in names {
            let path = (directory as NSString).appendingPathComponent(name)
            if isExcluded(path, excluded) { continue }
            if name.hasSuffix(".app") {
                if seen.insert(path).inserted {
                    entries.append(ApplicationEntry(name: displayName(forBundleAt: path), path: path))
                }
                continue
            }
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                collect(in: path, depth: depth + 1, excluded: excluded, seen: &seen, entries: &entries)
            }
        }
    }

    static func displayName(forBundleAt path: String) -> String {
        let plistPath = (path as NSString).appendingPathComponent("Contents/Info.plist")
        if let data = FileManager.default.contents(atPath: plistPath),
            let info = try? PropertyListDecoder().decode(InfoPlist.self, from: data)
        {
            if let name = info.displayName, !name.isEmpty { return name }
            if let name = info.bundleName, !name.isEmpty { return name }
        }
        let fileName = (path as NSString).lastPathComponent
        return String(fileName.dropLast(".app".count))
    }

    private struct InfoPlist: Decodable {
        var displayName: String?
        var bundleName: String?

        enum CodingKeys: String, CodingKey {
            case displayName = "CFBundleDisplayName"
            case bundleName = "CFBundleName"
        }
    }
}
