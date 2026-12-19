import Foundation
import Testing

@testable import TinybarCore

/// stdout / stderr を握ったまま 20 秒生きる孫を残す。待ってしまうとすぐ分かる長さにしてある。
/// Linux の Foundation は子に継承させた監視用の fd が閉じるまで終了を通知しないので、孫には 3 番以降を閉じさせる
/// (並列に走るほかのテストの分も継承するので広く閉じる。2 桁以上の fd を閉じられるよう bash で動かす)
private let lingeringDescendant =
    #"(for ((i = 3; i < 1024; i++)); do eval "exec $i>&-"; done; exec sleep 20) &"#

struct ChildProcessTests {
    private func run(_ script: String, timeout: Duration = .seconds(10), outputLimit: Int = 1024 * 1024) async throws
        -> ChildProcessOutput
    {
        try await ChildProcess.run(
            executable: "/bin/bash", arguments: ["-c", script], timeout: timeout, outputLimit: outputLimit)
    }

    @Test func returnsOutputAndStatus() async throws {
        let output = try await run("echo out; echo err >&2; exit 3")
        #expect(output.status == 3)
        #expect(String(decoding: output.stdout, as: UTF8.self) == "out\n")
        #expect(output.stderr == "err\n")
        #expect(!output.timedOut)
        #expect(!output.overflowed)
    }

    @Test func exitIsNotHeldUpByADescendantHoldingThePipes() async throws {
        let started = Date()
        let output = try await run("\(lingeringDescendant) echo done")
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(output.status == 0)
        #expect(String(decoding: output.stdout, as: UTF8.self) == "done\n")
    }

    @Test func timeoutIsNotHeldUpByADescendantHoldingThePipes() async throws {
        let started = Date()
        let output = try await run("\(lingeringDescendant) exec sleep 20", timeout: .milliseconds(300))
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(output.timedOut)
    }

    @Test func cancellationIsNotHeldUpByADescendantHoldingThePipes() async {
        let started = Date()
        let task = Task { try await run("\(lingeringDescendant) exec sleep 20") }
        try? await Task.sleep(for: .milliseconds(300))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date().timeIntervalSince(started) < 5)
    }

    @Test func overflowIsNotHeldUpByADescendantHoldingThePipes() async throws {
        let started = Date()
        let output = try await run("\(lingeringDescendant) head -c 100000 /dev/zero; exec sleep 20", outputLimit: 1000)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(output.overflowed)
    }

    @Test func outputWrittenJustBeforeExitIsKept() async throws {
        let output = try await run("head -c 300000 /dev/zero | tr '\\0' a")
        #expect(output.stdout.count == 300_000)
    }
}
