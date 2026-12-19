import Foundation
import Testing
import TinybarCore

@testable import tinybar

/// macOS の socket パス上限(104 バイト)に収まるよう /tmp 直下の短い名前にする
func shortTemporaryDirectory() throws -> URL {
    let url = URL(fileURLWithPath: "/tmp/tb-\(UUID().uuidString.prefix(8))", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ControlTests {
    // ControlClient.run は同期で応答を待ち、server の handler は MainActor で動くので、クライアントは main から外す
    private func send(_ request: ControlRequest, to path: String) async -> Int32 {
        await Task.detached { ControlClient.run(request, socketPath: path) }.value
    }

    @Test func roundTrip() async throws {
        let directory = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appending(path: "c.sock").path
        let received = Recorder<ControlRequest>()
        let server = ControlServer(path: path) { request in
            received.values.append(request)
            return request == .reload ? .ok("reloaded") : .error("not granted")
        }
        try server.start()
        defer { server.stop() }

        #expect(await send(.reload, to: path) == 0)
        #expect(await send(.accessibility, to: path) == 1)
        #expect(received.values == [.reload, .accessibility])
    }

    @Test func notRunningExitsWithTwo() async throws {
        let directory = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(await send(.reload, to: directory.appending(path: "missing.sock").path) == 2)
    }

    // 異常終了で残ったファイルがあると bind できないので、start が消してから作り直すことと、stop が片付けることを見る
    @Test func startReplacesLeftoverFileAndStopRemovesSocket() async throws {
        let directory = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appending(path: "c.sock").path
        try Data().write(to: URL(fileURLWithPath: path))
        let server = ControlServer(path: path) { _ in .ok("") }
        try server.start()
        #expect(await send(.reload, to: path) == 0)
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test func unknownRequestIsAnswered() async throws {
        let directory = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appending(path: "c.sock").path
        let server = ControlServer(path: path) { _ in .ok("") }
        try server.start()
        defer { server.stop() }

        let text = try await Task.detached { () throws -> String in
            var address = try UnixSocket.makeAddress(path: path)
            let fd = try UnixSocket.create()
            defer { close(fd) }
            _ = UnixSocket.withSockaddr(&address) { connect(fd, $0, $1) }
            UnixSocket.setReceiveTimeout(fd, seconds: 5)
            UnixSocket.send("bogus\n", to: fd)
            shutdown(fd, SHUT_WR)
            return UnixSocket.readToEnd(fd)
        }.value
        #expect(ControlResponse(text: text) == .error("unknown request: bogus"))
    }

    @Test func tooLongPathIsRejected() {
        let path = "/tmp/" + String(repeating: "x", count: 200)
        let error = #expect(throws: UnixSocketError.self) { try UnixSocket.makeAddress(path: path) }
        #expect(error?.code == ENAMETOOLONG)
    }

    @Test func readLineStopsAtNewlineAndLimit() throws {
        var fds: [Int32] = [0, 0]
        let result = socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
        try #require(result == 0)
        defer {
            close(fds[0])
            close(fds[1])
        }
        UnixSocket.setReceiveTimeout(fds[1], seconds: 2)

        UnixSocket.send("reload\n", to: fds[0])
        #expect(UnixSocket.readLine(fds[1]) == "reload\n")

        UnixSocket.send(String(repeating: "a", count: 2000), to: fds[0])
        let line = UnixSocket.readLine(fds[1], limit: 1024)
        #expect(line.count >= 1024)
        #expect(line.count < 2000)
    }
}
