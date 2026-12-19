import Foundation
import Testing

@testable import TinybarCore

private let python = "/usr/bin/python3"

/// macOS の /usr/bin/python3 は xcrun の shim で、初回は本体を探して結果を cache に書く。sandbox の中からは書けず、
/// 起動のたびに探し直して数秒かかるので、cache の無い環境(CI の runner)でも通るよう、先に sandbox の外で一度起動しておく。
/// 次に落ちたときに切り分けられるよう、かかった時間をログに残す
private let pythonWarmUp: Void = {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: python)
    process.arguments = ["-I", "-c", ""]
    process.standardInput = FileHandle.nullDevice
    let started = Date()
    do {
        try process.run()
        process.waitUntilExit()
        let elapsed = String(format: "%.2f", Date().timeIntervalSince(started))
        print("python warm-up: exit \(process.terminationStatus) after \(elapsed) s")
    } catch {
        print("python warm-up: failed to launch: \(error)")
    }
}()

@Suite(.enabled(if: FileManager.default.isExecutableFile(atPath: python)))
struct SafeEvaluatorTests {
    let evaluator = SafeEvaluator(pythonPath: python)

    init() {
        pythonWarmUp
    }

    @Test func integerYieldsFourBases() async throws {
        let results = try await evaluator.evaluate("0x1234+0x5678")
        #expect(
            results == [
                EvaluationResult(name: "dec", value: "26796"),
                EvaluationResult(name: "hex", value: "0x68ac"),
                EvaluationResult(name: "oct", value: "0o64254"),
                EvaluationResult(name: "bin", value: "0b110100010101100"),
            ])
    }

    @Test func nonIntegerYieldsSingleValue() async throws {
        #expect(try await evaluator.evaluate("7/2") == [EvaluationResult(value: "3.5")])
        #expect(try await evaluator.evaluate("'ab'*3") == [EvaluationResult(value: "ababab")])
    }

    @Test func invalidExpressionYieldsNothing() async throws {
        #expect(try await evaluator.evaluate("abc") == [])
        #expect(try await evaluator.evaluate("1+") == [])
        #expect(try await evaluator.evaluate("__import__('os')") == [])
    }

    @Test func blankExpressionSkipsPython() async throws {
        let broken = SafeEvaluator(pythonPath: "/nonexistent/python3")
        #expect(try await broken.evaluate("   ") == [])
    }

    @Test func runtimeErrorReportsLastStderrLine() async {
        await #expect(throws: SafeEvaluatorError.evaluationFailed("ZeroDivisionError: division by zero")) {
            try await evaluator.evaluate("1/0")
        }
    }

    @Test func missingPythonFailsToLaunch() async {
        let broken = SafeEvaluator(pythonPath: "/nonexistent/python3")
        do {
            _ = try await broken.evaluate("1+1")
            Issue.record("expected an error")
        } catch SafeEvaluatorError.launchFailed {
            // ok
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test func largeOutputDoesNotDeadlock() async throws {
        let results = try await evaluator.evaluate("'a'*100000")
        #expect(results.count == 1)
        #expect(results[0].value.count == 100000)
    }

    @Test func cancellationKillsPython() async {
        let started = Date()
        // 7**(10**8) は巨大な整数の累乗で 1 分以上かかる
        let task = Task { try await evaluator.evaluate("7**(10**8)") }
        try? await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date().timeIntervalSince(started) < 5)
    }

    @Test func runawayExpressionTimesOut() async {
        let started = Date()
        let impatient = SafeEvaluator(pythonPath: python, timeout: .milliseconds(300))
        await #expect(throws: SafeEvaluatorError.evaluationFailed("timed out")) {
            try await impatient.evaluate("7**(10**8)")
        }
        #expect(Date().timeIntervalSince(started) < 5)
    }

    @Test func oversizedOutputIsRejected() async {
        let small = SafeEvaluator(pythonPath: python, outputLimit: 1000)
        await #expect(throws: SafeEvaluatorError.evaluationFailed("output too large")) {
            try await small.evaluate("'a'*100000")
        }
    }
}
