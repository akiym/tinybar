import Foundation
import TinybarCore

/// `tinybar reload` / `tinybar accessibility`。起動中の app に要求を送り、応答を表示して終了する
enum ControlClient {
    /// 終了コードを返す。app に繋がらなければ 2、app が error を返せば 1
    static func run(_ request: ControlRequest, socketPath: String) -> Int32 {
        let response: ControlResponse
        do {
            response = try send(request, to: socketPath)
        } catch let error as UnixSocketError where error.isNotListening {
            StandardError.print("tinybar is not running")
            return 2
        } catch {
            StandardError.print("cannot talk to tinybar: \(error)")
            return 2
        }
        if response.isOK {
            if !response.message.isEmpty { print(response.message) }
            return 0
        }
        StandardError.print(response.message)
        return 1
    }

    private static func send(_ request: ControlRequest, to socketPath: String) throws -> ControlResponse {
        var address = try UnixSocket.makeAddress(path: socketPath)
        let fd = try UnixSocket.create()
        defer { close(fd) }
        guard UnixSocket.withSockaddr(&address, { connect(fd, $0, $1) }) == 0 else {
            throw UnixSocketError(operation: "connect", code: errno)
        }
        // 再読込でアラート(modal)が出ていると、閉じるまで応答が返らない
        UnixSocket.setReceiveTimeout(fd, seconds: 60)
        UnixSocket.send(request.rawValue + "\n", to: fd)
        shutdown(fd, SHUT_WR)
        let text = UnixSocket.readToEnd(fd)
        guard !text.isEmpty else { throw UnixSocketError(operation: "no response from tinybar", code: ETIMEDOUT) }
        guard let response = ControlResponse(text: text) else {
            throw UnixSocketError(operation: "invalid response from tinybar", code: EPROTO)
        }
        return response
    }
}
