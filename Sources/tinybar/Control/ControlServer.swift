import Foundation
import TinybarCore

/// CLI からの要求を Unix domain socket で受け付ける。1 接続につき 1 要求で、応答を書いたら閉じる
@MainActor
final class ControlServer {
    private let path: String
    private let handler: @MainActor (ControlRequest) -> ControlResponse
    private var listener: Int32 = -1
    private var source: DispatchSourceRead?

    init(path: String, handler: @escaping @MainActor (ControlRequest) -> ControlResponse) {
        self.path = path
        self.handler = handler
    }

    func start() throws {
        stop()
        var address = try UnixSocket.makeAddress(path: path)
        let fd = try UnixSocket.create()
        // 前回の異常終了で残った socket ファイルがあると bind できない
        unlink(path)
        guard UnixSocket.withSockaddr(&address, { bind(fd, $0, $1) }) == 0 else {
            let code = errno
            close(fd)
            throw UnixSocketError(operation: "bind", code: code)
        }
        guard listen(fd, 8) == 0 else {
            let code = errno
            close(fd)
            unlink(path)
            throw UnixSocketError(operation: "listen", code: code)
        }
        listener = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.acceptConnection() }
        }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
        guard listener >= 0 else { return }
        close(listener)
        listener = -1
        unlink(path)
    }

    private func acceptConnection() {
        let client = accept(listener, nil, nil)
        guard client >= 0 else { return }
        // 繋いだまま何も書かないクライアントで読み取りスレッドを塞がないよう期限を付ける
        UnixSocket.setReceiveTimeout(client, seconds: 2)
        DispatchQueue.global().async { [weak self] in
            let line = UnixSocket.readLine(client)
            Task { @MainActor in
                defer { close(client) }
                guard let self else { return }
                let response: ControlResponse
                if let request = ControlRequest(line: line) {
                    response = self.handler(request)
                } else {
                    response = .error("unknown request: \(line.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
                UnixSocket.send(response.encoded(), to: client)
            }
        }
    }
}
