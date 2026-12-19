import Foundation
import Testing
import TinybarCore

@Suite(.serialized, .timeLimit(.minutes(2))) struct E2ETests {
    @Test func firstLaunchWritesDefaultConfigAndAnswers() async throws {
        let tinybar = try TinybarProcess()
        defer { tinybar.cleanUp() }
        try tinybar.launch()
        try await tinybar.waitUntilReady()
        #expect(try String(contentsOf: tinybar.configFile, encoding: .utf8) == ConfigLoader.defaultTOML)
    }

    @Test func reloadAnswersOK() async throws {
        let tinybar = try TinybarProcess()
        defer { tinybar.cleanUp() }
        try tinybar.launch()
        try await tinybar.waitUntilReady()
        let result = try tinybar.run(["reload"])
        #expect(result.status == 0)
        #expect(result.stdout == "reloaded\n")
    }

    @Test func invalidConfigIsReportedByReloadAndWatcher() async throws {
        let tinybar = try TinybarProcess()
        defer { tinybar.cleanUp() }
        try tinybar.launch()
        try await tinybar.waitUntilReady()

        try Data("[launcher]\nmax_results = 0\n".utf8).write(to: tinybar.configFile, options: .atomic)
        try await tinybar.waitUntil("auto-reload alert") {
            tinybar.stderrText.contains("alert: Failed to load config")
        }
        let result = try tinybar.run(["reload"])
        #expect(result.status == 1)
        #expect(result.stderr.contains("launcher.max_results: must be 1 or greater"))
    }

    @Test func accessibilityAnswersWithoutTransportError() async throws {
        let tinybar = try TinybarProcess()
        defer { tinybar.cleanUp() }
        try tinybar.launch()
        try await tinybar.waitUntilReady()
        let result = try tinybar.run(["accessibility"])
        // ランナーに Accessibility が付いているかは環境次第なので、応答が返ること(2 でないこと)だけを見る
        #expect(result.status == 0 || result.status == 1)
        if result.status == 0 {
            #expect(result.stdout == "granted\n")
        } else {
            #expect(result.stderr.hasPrefix("not granted"))
        }
    }

    @Test func killedAppIsReportedAndRestartRecovers() async throws {
        let tinybar = try TinybarProcess()
        defer { tinybar.cleanUp() }
        try tinybar.launch()
        try await tinybar.waitUntilReady()
        tinybar.kill()

        let stale = try tinybar.run(["reload"])
        #expect(stale.status == 2)
        #expect(stale.stderr == "tinybar is not running\n")

        try tinybar.launch()
        try await tinybar.waitUntilReady()
        #expect(try tinybar.run(["reload"]).status == 0)
    }

    @Test func unknownArgumentPrintsUsage() throws {
        let tinybar = try TinybarProcess()
        defer { tinybar.cleanUp() }
        let result = try tinybar.run(["bogus"])
        #expect(result.status == 1)
        #expect(result.stderr.hasPrefix("usage: tinybar"))
        #expect(!FileManager.default.fileExists(atPath: tinybar.socket.path))
    }
}
