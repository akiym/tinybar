import Foundation

public enum SafeEvaluatorError: Error, Equatable, Sendable, CustomStringConvertible {
    case scriptNotFound
    case launchFailed(String)
    case evaluationFailed(String)
    case invalidOutput

    public var description: String {
        switch self {
        case .scriptNotFound: "safeeval.py not found"
        case .launchFailed(let message): "failed to launch python: \(message)"
        case .evaluationFailed(let message): message
        case .invalidOutput: "failed to parse python output"
        }
    }
}

/// 同梱の safeeval.py で python の式を評価する
public struct SafeEvaluator: Sendable {
    public var pythonPath: String
    public var timeout: Duration
    /// stdout / stderr それぞれの上限(バイト)
    public var outputLimit: Int

    public init(pythonPath: String, timeout: Duration = .seconds(5), outputLimit: Int = 1024 * 1024) {
        self.pythonPath = pythonPath
        self.timeout = timeout
        self.outputLimit = outputLimit
    }

    // .app では bundle.sh が Contents/Resources に置いたものを使い、swift run / swift test では SwiftPM の resource bundle を使う
    private static var scriptURL: URL? {
        Bundle.main.url(forResource: "safeeval", withExtension: "py")
            ?? Bundle.module.url(forResource: "safeeval", withExtension: "py")
    }

    #if os(macOS)
    // 子プロセスは TCC 上 tinybar の権限(Accessibility)で動く。python.path は誰でも書ける設定ファイルの値なので、
    // 差し替えられた実行ファイルがその権限を使えないよう、読み取りと exec だけを許す sandbox に入れる。
    // mach-lookup を許していないので WindowServer や他アプリの AX には届かず、書き込みとネットワークも無い
    private static let sandboxExecPath = "/usr/bin/sandbox-exec"
    private static let sandboxProfile = """
        (version 1)
        (deny default)
        (import "system.sb")
        (allow process-exec*)
        (allow process-fork)
        (allow file-read*)
        (allow sysctl-read)
        """
    #endif

    /// 式を渡す環境変数。引数で渡すと評価中は ps で他のユーザーからも見える。環境変数は本人にしか見えない
    static let expressionVariable = "TINYBAR_EXPRESSION"

    private func command(script: URL) throws -> (executable: String, arguments: [String]) {
        // -I は isolated mode。PYTHON* 環境変数と cwd の sys.path 追加を無効にする
        let arguments = ["-I", script.path]
        #if os(macOS)
        // sandbox-exec 越しだと python が無くても起動自体は成功し、終了コードでしか分からなくなる
        guard FileManager.default.isExecutableFile(atPath: pythonPath) else {
            throw SafeEvaluatorError.launchFailed("\(pythonPath) is not executable")
        }
        return (Self.sandboxExecPath, ["-p", Self.sandboxProfile, pythonPath] + arguments)
        #else
        return (pythonPath, arguments)
        #endif
    }

    public func evaluate(_ expression: String) async throws -> [EvaluationResult] {
        let expression = expression.trimmingCharacters(in: .whitespaces)
        guard !expression.isEmpty else { return [] }
        guard let script = Self.scriptURL else {
            throw SafeEvaluatorError.scriptNotFound
        }
        let command = try command(script: script)
        let output: ChildProcessOutput
        do {
            output = try await ChildProcess.run(
                executable: command.executable, arguments: command.arguments,
                environment: [Self.expressionVariable: expression], timeout: timeout, outputLimit: outputLimit)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw SafeEvaluatorError.launchFailed(error.localizedDescription)
        }
        // 巨大な累乗や文字列の繰り返しは CPU とメモリを使い続けるので、待たずに打ち切る
        if output.timedOut { throw SafeEvaluatorError.evaluationFailed("timed out") }
        if output.overflowed { throw SafeEvaluatorError.evaluationFailed("output too large") }
        guard output.status == 0 else {
            let lastLine = output.stderr
                .split(whereSeparator: \.isNewline)
                .last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            throw SafeEvaluatorError.evaluationFailed(lastLine.map(String.init) ?? "exit status \(output.status)")
        }
        guard let results = try? JSONDecoder().decode([EvaluationResult].self, from: output.stdout) else {
            throw SafeEvaluatorError.invalidOutput
        }
        return results
    }
}
