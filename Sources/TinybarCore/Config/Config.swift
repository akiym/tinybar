public enum WindowCommand: String, CaseIterable, Sendable, Hashable {
    case left, right, up, down, maximize
    case nextDisplay = "next_display"
}

public struct Snippet: Hashable, Sendable {
    public var name: String
    public var keywords: [String]
    public var body: String

    public init(name: String, keywords: [String] = [], body: String) {
        self.name = name
        self.keywords = keywords
        self.body = body
    }
}

/// ランチャーのパネルをどこに出すか
public enum LauncherPosition: String, CaseIterable, Sendable {
    /// 画面中央寄り (上から 1/8 の位置)
    case center
    /// メニューバー直下に垂れ下がる
    case top
}

/// 特定のアプリでコピーした内容を書き換えるルール。applications のアプリが前面にあるときだけ適用する
public struct ClipboardRewriteRule: Equatable, Sendable {
    public var applications: [String]
    /// テキスト全体が URL のとき消す query parameter の名前
    public var stripQueryParameters: [String]
    /// NSRegularExpression のパターン。全てのマッチを replacement に置き換える
    public var pattern: String?
    public var replacement: String

    public init(
        applications: [String], stripQueryParameters: [String] = [], pattern: String? = nil, replacement: String = ""
    ) {
        self.applications = applications
        self.stripQueryParameters = stripQueryParameters
        self.pattern = pattern
        self.replacement = replacement
    }
}

public struct Config: Equatable, Sendable {
    public struct Hotkeys: Equatable, Sendable {
        /// モードごとのランチャーを開くキー。root は必ず入っている
        public var modes: [LauncherMode: KeyCombo]
        public var window: [WindowCommand: KeyCombo]

        public init(modes: [LauncherMode: KeyCombo], window: [WindowCommand: KeyCombo]) {
            self.modes = modes
            self.window = window
        }
    }

    public struct Launcher: Equatable, Sendable {
        public var maxResults: Int
        /// ランチャーを開いている間に選ぶ入力ソースの ID (kTISPropertyInputSourceID)。nil なら切り替えない
        public var inputSource: String?
        public var position: LauncherPosition
        /// スクリーンキャプチャや画面共有の映像からランチャーを除外する (NSWindow.sharingType = .none)
        public var hideFromCapture: Bool

        public init(maxResults: Int, inputSource: String?, position: LauncherPosition, hideFromCapture: Bool) {
            self.maxResults = maxResults
            self.inputSource = inputSource
            self.position = position
            self.hideFromCapture = hideFromCapture
        }
    }

    public struct Applications: Equatable, Sendable {
        public var directories: [String]
        /// directories の走査でスキップするディレクトリ (配下も含む)
        public var excludedDirectories: [String]
        /// アプリの表示名から、検索でその名前と同じように当たる別名への対応
        public var aliases: [String: [String]]

        public init(directories: [String], excludedDirectories: [String], aliases: [String: [String]] = [:]) {
            self.directories = directories
            self.excludedDirectories = excludedDirectories
            self.aliases = aliases
        }
    }

    public struct Clipboard: Equatable, Sendable {
        public var maxItems: Int
        /// この bundle ID のアプリが前面にある間のコピーは履歴に残さない
        public var disabledApplications: [String]
        public var rewrites: [ClipboardRewriteRule]
        /// false なら履歴をディスクに書かず、既存のファイルも消す
        public var persist: Bool

        public init(maxItems: Int, disabledApplications: [String], rewrites: [ClipboardRewriteRule], persist: Bool) {
            self.maxItems = maxItems
            self.disabledApplications = disabledApplications
            self.rewrites = rewrites
            self.persist = persist
        }
    }

    public struct Python: Equatable, Sendable {
        public var path: String

        public init(path: String) {
            self.path = path
        }
    }

    public struct GitHub: Equatable, Sendable {
        /// 通知を取りに行く間隔 (秒)
        public var interval: Int
        /// GitHub Enterprise の API ベース URL。nil なら GHE は使わない
        public var enterpriseAPI: String?

        public init(interval: Int, enterpriseAPI: String?) {
            self.interval = interval
            self.enterpriseAPI = enterpriseAPI
        }
    }

    public var hotkeys: Hotkeys
    public var launcher: Launcher
    public var applications: Applications
    public var clipboard: Clipboard
    public var python: Python
    public var github: GitHub
    public var snippets: [Snippet]

    public init(
        hotkeys: Hotkeys,
        launcher: Launcher,
        applications: Applications,
        clipboard: Clipboard,
        python: Python,
        github: GitHub,
        snippets: [Snippet]
    ) {
        self.hotkeys = hotkeys
        self.launcher = launcher
        self.applications = applications
        self.clipboard = clipboard
        self.python = python
        self.github = github
        self.snippets = snippets
    }
}

public struct ConfigError: Error, Equatable, Sendable, CustomStringConvertible {
    public let key: String
    public let message: String

    public init(key: String, message: String) {
        self.key = key
        self.message = message
    }

    public var description: String {
        key.isEmpty ? message : "\(key): \(message)"
    }
}
