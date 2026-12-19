import Foundation

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct ChildProcessOutput: Sendable {
    var status: Int32
    var stdout: Data
    var stderr: String
    /// timeout で kill した
    var timedOut: Bool
    /// stdout か stderr が outputLimit を超えたので kill した
    var overflowed: Bool
}

enum ChildProcess {
    /// 終了まで待って stdout / stderr を返す。Task のキャンセル・timeout・出力の超過で子を kill する。
    /// 待つのは起動した子だけ。子が残した子孫がパイプを握っていても、その終了は待たない
    /// 起動できなければ Process.run のエラーを、キャンセルされていれば CancellationError を投げる
    /// environment は親の環境変数に足す分
    static func run(
        executable: String, arguments: [String], environment: [String: String] = [:], timeout: Duration,
        outputLimit: Int
    ) async throws -> ChildProcessOutput {
        let box = ProcessBox(executable: executable, arguments: arguments, environment: environment)
        // パイプのバッファを超える出力で子が書き込み待ちのまま終了できなくなるのを防ぐため、終了を待つ前から読み続ける
        async let stdout = box.read(box.stdout.fileHandleForReading, limit: outputLimit)
        async let stderr = box.read(box.stderr.fileHandleForReading, limit: outputLimit)
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            // 終了と入れ違いになったときに、正常に終わった評価を timeout 扱いにしない
            if box.process.isRunning { box.kill(because: .timedOut) }
        }
        defer { watchdog.cancel() }
        do {
            // 起動前にキャンセル済みだと onCancel は何も止められず、不要な子が timeout まで残る
            try Task.checkCancellation()
            try await withTaskCancellationHandler {
                try await box.waitForExit()
            } onCancel: {
                box.forceKill()
            }
        } catch {
            // 起動に失敗すると書き込み側が閉じられず読み取りが EOF にならないので、こちらで閉じる
            box.closeWriteEnds()
            _ = await (stdout, stderr)
            throw error
        }
        let output = ChildProcessOutput(
            status: box.process.terminationStatus,
            stdout: await stdout,
            stderr: String(decoding: await stderr, as: UTF8.self),
            timedOut: box.killReason == .timedOut,
            overflowed: box.killReason == .overflowed
        )
        try Task.checkCancellation()
        return output
    }
}

/// Process は Sendable ではないが、kill(2) は他スレッドから呼んでも安全なので cancel ハンドラへ渡せるよう包む
private final class ProcessBox: @unchecked Sendable {
    enum KillReason {
        case timedOut, overflowed
    }

    let process = Process()
    let stdout = Pipe()
    let stderr = Pipe()
    private let lock = NSLock()
    private var reason: KillReason?
    private var killRequested = false
    private var exited = false

    /// 最初に kill した理由。キャンセルや自然終了なら nil
    var killReason: KillReason? {
        lock.withLock { reason }
    }

    init(executable: String, arguments: [String], environment: [String: String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, added in added }
        }
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice
    }

    func waitForExit() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in
                self.lock.withLock { self.exited = true }
                continuation.resume()
            }
            do {
                try process.run()
                // 起動する前に kill を頼まれていたら、そのときは送る相手がいなかった
                if lock.withLock({ killRequested }) { forceKill() }
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    func kill(because newReason: KillReason) {
        lock.withLock { if reason == nil { reason = newReason } }
        forceKill()
    }

    func forceKill() {
        lock.withLock { killRequested = true }
        let pid = process.processIdentifier
        // pid 0 に送るとプロセスグループ全体が対象になるので必ず弾く
        guard process.isRunning, pid > 0 else { return }
        // Linux では Dispatch や協調スレッドから spawn した子が大半のシグナルをブロックしたまま始まり、
        // terminate() の SIGTERM が届かない。SIGKILL はブロックできない
        Foundation.kill(pid, SIGKILL)
    }

    func closeWriteEnds() {
        try? stdout.fileHandleForWriting.close()
        try? stderr.fileHandleForWriting.close()
    }

    /// EOF まで読む。limit を超えたら子を kill する。
    /// 子が残した子孫が書き込み側を握っていると EOF は来ないので、kill した後と、子が終わってパイプが空になった後は待たない
    func read(_ handle: FileHandle, limit: Int) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: self.readBlocking(handle.fileDescriptor, limit: limit))
            }
        }
    }

    private func readBlocking(_ descriptor: Int32, limit: Int) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let (killed, exited) = lock.withLock { (killRequested, self.exited) }
            // kill した評価の出力は使わない
            if killed { return Data() }
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&poller, 1, 50)
            if ready < 0 {
                if errno == EINTR { continue }
                return data
            }
            if ready == 0 {
                // 子が書いた分は終了の時点でパイプに入りきっているので、空なら読み残しは無い
                if exited { return data }
                continue
            }
            let count = Foundation.read(descriptor, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                return data
            }
            data.append(contentsOf: buffer[0..<count])
            if data.count > limit {
                kill(because: .overflowed)
                return Data()
            }
        }
    }
}
