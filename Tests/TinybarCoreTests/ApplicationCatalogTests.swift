import Foundation
import Testing

@testable import TinybarCore

@Suite struct ApplicationCatalogTests {
    private func makeFixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tinybar-catalog-\(UUID().uuidString)")
        let fm = FileManager.default
        func app(_ relative: String, displayName: String? = nil, bundleName: String? = nil, plist: Bool = true) throws {
            let dir = root.appendingPathComponent(relative).appendingPathComponent("Contents")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            guard plist else { return }
            var entries = ""
            if let displayName { entries += "<key>CFBundleDisplayName</key><string>\(displayName)</string>" }
            if let bundleName { entries += "<key>CFBundleName</key><string>\(bundleName)</string>" }
            let xml = """
                <?xml version="1.0" encoding="UTF-8"?>
                <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
                <plist version="1.0"><dict>\(entries)</dict></plist>
                """
            try xml.write(to: dir.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        }
        try app("Zeta.app", displayName: "Alpha", bundleName: "ZetaBundle")
        try app("Beta.app", bundleName: "Beta Name")
        try app("Gamma.app", plist: false)
        try app("Utilities/Delta.app", displayName: "Delta")
        try app("Utilities/Deep/Epsilon.app", displayName: "Epsilon")
        try app("Zeta.app/Contents/Nested.app", displayName: "Nested")
        try fm.createDirectory(at: root.appendingPathComponent("plain-dir"), withIntermediateDirectories: true)
        return root
    }

    @Test func scansTwoLevelsAndResolvesNames() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let entries = ApplicationCatalog.scan(directories: [root.path])
        #expect(entries.map(\.name) == ["Alpha", "Beta Name", "Delta", "Gamma"])
        #expect(entries.first?.path == root.appendingPathComponent("Zeta.app").path)
    }

    @Test func ignoresMissingDirectoriesAndDuplicates() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let entries = ApplicationCatalog.scan(directories: ["/nonexistent/dir", root.path, root.path])
        #expect(entries.count == 4)
    }
}

@Suite struct ApplicationCatalogExclusionTests {
    private func makeFixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tinybar-catalog-excl-\(UUID().uuidString)")
        let fm = FileManager.default
        for relative in [
            "Alpha.app", "Chrome Apps.localized/Gmail.app", "Chrome Apps.localized/Nested/Deep.app",
            "Utilities/Delta.app",
        ] {
            try fm.createDirectory(
                at: root.appendingPathComponent(relative).appendingPathComponent("Contents"),
                withIntermediateDirectories: true)
        }
        return root
    }

    @Test func skipsExcludedDirectorySubtree() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let excluded = root.appendingPathComponent("Chrome Apps.localized").path
        let entries = ApplicationCatalog.scan(directories: [root.path], excluding: [excluded])
        #expect(entries.map(\.name) == ["Alpha", "Delta"])
    }

    @Test func ignoresTrailingSlashInExcludedDirectory() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let excluded = root.appendingPathComponent("Chrome Apps.localized").path + "/"
        let entries = ApplicationCatalog.scan(directories: [root.path], excluding: [excluded])
        #expect(entries.map(\.name) == ["Alpha", "Delta"])
    }

    @Test func skipsRootDirectoryWhenExcluded() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let entries = ApplicationCatalog.scan(directories: [root.path], excluding: [root.path])
        #expect(entries.isEmpty)
    }

    @Test func doesNotExcludeSiblingWithSamePrefix() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        // "Util" は "Utilities" の前方一致だがディレクトリ境界が違うので除外されない
        let excluded = root.appendingPathComponent("Util").path
        let entries = ApplicationCatalog.scan(directories: [root.path], excluding: [excluded])
        #expect(entries.map(\.name).contains("Delta"))
    }
}
