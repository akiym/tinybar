/// CLI (`tinybar reload` など) と起動中の app の間の通信形式。
/// 1 接続につき要求 1 行を送り、状態行 (`ok` / `error`) と本文を受け取る
public enum ControlRequest: String, CaseIterable, Sendable {
    case reload
    case accessibility

    public init?(line: String) {
        self.init(rawValue: line.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

public enum ControlResponse: Equatable, Sendable {
    case ok(String)
    case error(String)

    public var message: String {
        switch self {
        case .ok(let message), .error(let message): message
        }
    }

    public var isOK: Bool {
        if case .ok = self { return true }
        return false
    }

    public init?(text: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let status = lines.first else { return nil }
        var message = lines.dropFirst().joined(separator: "\n")
        if message.hasSuffix("\n") { message.removeLast() }
        switch status {
        case "ok": self = .ok(message)
        case "error": self = .error(message)
        default: return nil
        }
    }

    public func encoded() -> String {
        let status = isOK ? "ok" : "error"
        return message.isEmpty ? "\(status)\n" : "\(status)\n\(message)\n"
    }
}
