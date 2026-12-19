import Foundation
import Testing

@testable import tinybar

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ConfigWatcherTests {
    private func waitUntil(seconds: Double = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// 設定ファイルを置いた一時ディレクトリを監視しながら body を実行し、終わったら監視を止めて片付ける
    private func withWatcher(_ body: (_ file: URL, _ changes: Recorder<Void>) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "tinybar-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "config.toml")
        try Data("a = 1\n".utf8).write(to: file)
        let changes = Recorder<Void>()
        let watcher = ConfigWatcher(directory: directory, file: file) { changes.values.append(()) }
        watcher.start()
        defer { watcher.stop() }
        try await body(file, changes)
    }

    @Test func atomicSaveIsReportedOnce() async throws {
        try await withWatcher { file, changes in
            try Data("a = 2\n".utf8).write(to: file, options: .atomic)
            try await waitUntil { changes.values.count >= 1 }
            // デバウンス(300ms)より長く待っても増えないこと
            try await Task.sleep(for: .milliseconds(700))
            #expect(changes.values.count == 1)
        }
    }

    @Test func inPlaceWriteIsReported() async throws {
        try await withWatcher { file, changes in
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: Data("a = 3\n".utf8))
            try handle.close()
            try await waitUntil { changes.values.count >= 1 }
            try await Task.sleep(for: .milliseconds(700))
            #expect(changes.values.count == 1)
        }
    }

    @Test func keepsWatchingAfterRename() async throws {
        try await withWatcher { file, changes in
            try Data("a = 2\n".utf8).write(to: file, options: .atomic)
            try await waitUntil { changes.values.count >= 1 }
            try await Task.sleep(for: .milliseconds(500))
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("b = 1\n".utf8))
            try handle.close()
            try await waitUntil { changes.values.count >= 2 }
            #expect(changes.values.count == 2)
        }
    }
}
