/// 行を実行したときに app 側へ頼む動作
public enum LauncherAction: Equatable, Sendable {
    case copy(String)
    /// ランチャーを開く前に前面にいたアプリへ貼り付ける
    case paste(String)
    case open(ApplicationEntry)
    case command(Command)
}
