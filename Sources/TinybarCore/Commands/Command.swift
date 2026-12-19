/// ランチャーの root 候補として出すコマンド。clipboard・snippets の呼び出しと window 操作は hotkey 専用なのでここには含めない。
/// rawValue は選択学習のキーとして selection_history に保存されるので、case 名を変えると学習済みの選択が効かなくなる
public enum Command: String, CaseIterable, Sendable, Hashable {
    case convert
    case python
    case rescanApplications
    case pauseClipboard
    case resumeClipboard

    public var title: String {
        switch self {
        case .convert: "Convert"
        case .python: "Python"
        case .rescanApplications: "Rescan Applications"
        case .pauseClipboard: "Pause Clipboard"
        case .resumeClipboard: "Resume Clipboard"
        }
    }

    public var keywords: [String] {
        switch self {
        case .convert: ["convert", "encode", "decode"]
        case .python: ["python", "calc"]
        case .rescanApplications: ["rescan", "apps"]
        case .pauseClipboard: ["pause", "clipboard"]
        case .resumeClipboard: ["resume", "clipboard"]
        }
    }
}
