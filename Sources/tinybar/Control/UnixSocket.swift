import Foundation

struct UnixSocketError: Error, CustomStringConvertible {
    let operation: String
    let code: Int32

    var description: String { "\(operation): \(String(cString: strerror(code)))" }

    var isNotListening: Bool { code == ENOENT || code == ECONNREFUSED }
}

/// ControlServer (app 側) と ControlClient (CLI 側) で共有する POSIX socket の薄い補助
enum UnixSocket {
    static func makeAddress(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = path.utf8CString
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count <= capacity else {
            throw UnixSocketError(operation: "socket path too long", code: ENAMETOOLONG)
        }
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { buffer in
                for (index, byte) in bytes.enumerated() { buffer[index] = byte }
            }
        }
        return address
    }

    static func withSockaddr<T>(_ address: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
        }
    }

    static func create() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw UnixSocketError(operation: "socket", code: errno) }
        // 相手が先に閉じた後の write で SIGPIPE が飛ぶとプロセスごと落ちる
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    static func setReceiveTimeout(_ fd: Int32, seconds: Int) {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    /// 改行か EOF まで読む。limit を超えたら打ち切る
    static func readLine(_ fd: Int32, limit: Int = 1024) -> String {
        receive(fd, limit: limit, bufferSize: 256, stopsAtNewline: true)
    }

    static func readToEnd(_ fd: Int32, limit: Int = 64 * 1024) -> String {
        receive(fd, limit: limit, bufferSize: 4096, stopsAtNewline: false)
    }

    private static func receive(_ fd: Int32, limit: Int, bufferSize: Int, stopsAtNewline: Bool) -> String {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while data.count < limit {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
            if stopsAtNewline, buffer[..<count].contains(UInt8(ascii: "\n")) { break }
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func send(_ text: String, to fd: Int32) {
        let bytes = Array(text.utf8)
        var offset = 0
        while offset < bytes.count {
            let count = bytes[offset...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard count > 0 else { break }
            offset += count
        }
    }
}
