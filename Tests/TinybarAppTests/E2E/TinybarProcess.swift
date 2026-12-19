import Foundation
import Testing
import TinybarCore

struct CommandResult {
    var status: Int32
    var stdout: String
    var stderr: String
}

/// ビルド済みの tinybar を TINYBAR_TEST_ROOT 付きで動かす。app 本体も CLI も同じ隔離ディレクトリを見る
final class TinybarProcess {
    let root: URL
    private var app: Process?
    private var appExited: DispatchSemaphore?
    private var appStderr: URL { root.appending(path: "app.stderr") }

    var configFile: URL { root.appending(path: "config/config.toml") }
    var socket: URL { root.appending(path: "data/control.sock") }

    init() throws {
        root = try shortTemporaryDirectory()
    }

    /// テストは実行ファイルを起動するだけでビルドはしないので、無ければ何をすべきかを書いて落とす
    static func executable() throws -> URL {
        if let override = ProcessInfo.processInfo.environment["TINYBAR_E2E_BINARY"] {
            return URL(fileURLWithPath: override)
        }
        // swiftpm-testing-helper は .xctest を dlopen で読むので allBundles に載らないことがある。
        // Bundle(for:) はクラスの属するイメージから引くので、その場合でも .xctest に辿り着ける
        let bundles = [Bundle(for: TinybarProcess.self)] + Bundle.allBundles
        for bundle in bundles where bundle.bundleURL.pathExtension == "xctest" {
            let candidate = bundle.bundleURL.deletingLastPathComponent().appending(path: "tinybar")
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let fallback = packageRoot.appending(path: ".build/debug/tinybar")
        guard FileManager.default.isExecutableFile(atPath: fallback.path) else {
            throw E2EError("tinybar executable not found; run `swift build` before `swift test`")
        }
        return fallback
    }

    private var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment[AppLocations.testRootVariable] = root.path
        return environment
    }

    func launch() throws {
        let process = Process()
        process.executableURL = try Self.executable()
        process.environment = environment
        FileManager.default.createFile(atPath: appStderr.path, contents: nil)
        let stderrHandle = try FileHandle(forWritingTo: appStderr)
        // 子には複製した fd が渡るので、こちらの分は起動後に閉じて再起動のたびに漏らさない
        defer { try? stderrHandle.close() }
        process.standardError = stderrHandle
        process.standardOutput = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        appExited = try Self.start(process)
        app = process
    }

    func kill() {
        guard let app, let appExited else { return }
        if app.isRunning { app.terminate() }
        if appExited.wait(timeout: .now() + 5) == .timedOut {
            Darwin.kill(app.processIdentifier, SIGKILL)
            _ = appExited.wait(timeout: .now() + 5)
        }
        self.app = nil
        self.appExited = nil
    }

    /// waitUntilExit は呼んだスレッドの run loop を回して終了の通知を待つ。async のテストは await の後に
    /// 別の協調スレッドで再開するので、通知が届かず子が終わっていても返らないことがあった。
    /// 終了は dispatch のキューで呼ばれる terminationHandler で受け、期限つきで待つ
    private static func start(_ process: Process) throws -> DispatchSemaphore {
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        return exited
    }

    func cleanUp() {
        kill()
        try? FileManager.default.removeItem(at: root)
    }

    var stderrText: String {
        (try? String(contentsOf: appStderr, encoding: .utf8)) ?? ""
    }

    /// CLI を同じ隔離ディレクトリで実行する。出力は短いので終了後にまとめて読む
    func run(_ arguments: [String]) throws -> CommandResult {
        let process = Process()
        process.executableURL = try Self.executable()
        process.arguments = arguments
        process.environment = environment
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
        let exited = try Self.start(process)
        // CLI は応答を最大 60 秒待つので、それより長く待っても終わらなければ詰まったとみなす
        if exited.wait(timeout: .now() + 90) == .timedOut {
            process.terminate()
            throw E2EError("tinybar \(arguments.joined(separator: " ")) did not exit\napp stderr:\n\(stderrText)")
        }
        return CommandResult(
            status: process.terminationStatus,
            stdout: String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
            stderr: String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        )
    }

    func waitUntil(seconds: Double = 10, _ description: String, _ condition: () throws -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw E2EError("timed out waiting for \(description)\napp stderr:\n\(stderrText)")
    }

    /// socket ファイルができても listen 前の可能性があるので、CLI が応答するまで待つ。
    /// reload だと待つたびに設定の再適用(ホットキー登録やアプリの再走査)が走るので、副作用の無い accessibility で確かめる
    func waitUntilReady() async throws {
        try await waitUntil("control socket") {
            guard FileManager.default.fileExists(atPath: socket.path) else { return false }
            return try run(["accessibility"]).status != 2
        }
    }
}

struct E2EError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
