/// rawValue は入力履歴のキーとして query_history に保存されるので、case 名を変えるとそのモードの履歴が効かなくなる
public enum LauncherMode: String, CaseIterable, Sendable {
    case root, clipboard, snippets, python, convert
}

extension LauncherMode {
    /// 入力履歴をディスクに書くか。convert にはデコードしたい token などを打ち込むので、起動中のメモリにだけ持つ
    public var persistsQueryHistory: Bool {
        self != .convert
    }

    /// [hotkeys] でこのモードを開くキーの名前
    public var hotkeyName: String {
        self == .root ? "launcher" : rawValue
    }
}
