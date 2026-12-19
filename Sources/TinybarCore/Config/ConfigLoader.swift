import Foundation
import TOMLDecoder

public enum ConfigLoader {
    public static let defaultLauncherHotkey = "opt+space"
    public static let defaultMaxResults = 8
    public static let defaultClipboardMaxItems = 200
    public static let defaultClipboardDisabledApplications = ["com.apple.keychainaccess", "com.apple.Passwords"]
    public static let defaultApplicationDirectories = ["/Applications", "/System/Applications", "~/Applications"]
    public static let defaultPythonPath = "/usr/bin/python3"
    public static let defaultGitHubInterval = 60

    /// 設定ファイルが無いときに書き出す雛形。読むと defaultConfig と同じ設定になるように、既定値の無い項目は例としてコメントにしておく
    public static let defaultTOML = """
        # tinybar の設定ファイル。保存すると自動で再読込される。
        # コメントになっていない値は、その項目を省略したときの既定値と同じ。
        # ホットキーは "cmd+shift+v" のように 修飾子+キー で書く。
        # 修飾子: cmd / ctrl / opt / shift
        # キー: a-z, 0-9, space, return, tab, escape, delete, left, right, up, down, f1-f12, 記号

        [hotkeys]
        launcher = "opt+space"
        # clipboard = "ctrl+shift+c"
        # snippets = "ctrl+shift+e"
        # python = ""
        # convert = ""

        #[hotkeys.window]
        #left = "cmd+opt+left"
        #right = "cmd+opt+right"
        #up = "cmd+opt+up"
        #down = "cmd+opt+down"
        #maximize = "cmd+opt+m"
        #next_display = "cmd+opt+n"

        [launcher]
        max_results = 8
        # center か top
        position = "center"
        hide_from_capture = true
        # ランチャーを開いている間だけ切り替える入力ソースの ID
        # input_source = "com.apple.keylayout.ABC"

        [applications]
        directories = ["/Applications", "/System/Applications", "~/Applications"]
        # excluded_directories = ["~/Applications/Chrome Apps.localized"]

        # アプリを別名でも検索できるようにする。キーはランチャーに表示される名前
        #[applications.aliases]
        #"1Password" = ["pw"]

        [clipboard]
        max_items = 200
        disabled_applications = ["com.apple.keychainaccess", "com.apple.Passwords"]
        # false にすると履歴をディスクに書かない(既存のファイルも消す)
        persist = true

        #[[clipboard.rewrites]]
        #applications = ["com.openai.chat"]
        #strip_query_parameters = ["utm_source"]

        [python]
        path = "/usr/bin/python3"

        [github]
        interval = 60
        # enterprise_api = ""

        #[[snippets]]
        #name = ""
        #keywords = [""]
        #body = \"\"\"
        #\"\"\"

        """

    /// 設定ファイルが読めないときの代わり。空の TOML と同じ扱いにして、既定値の出所を load に一本化する
    public static func defaultConfig(homeDirectory: String) -> Config {
        // 空の TOML が読めないのは実装の誤りなので、ここで落としてテストで気付けるようにする
        try! load(toml: "", homeDirectory: homeDirectory)  // swiftlint:disable:this force_try
    }

    public static func load(toml: String, homeDirectory: String) throws -> Config {
        let raw: RawConfig
        // TOMLDecoder は全角スペースや単独の CR を空白と見なさず構文エラーにするので、それらだけのファイルも空の設定として読む
        if toml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            raw = RawConfig()
        } else {
            do {
                raw = try TOMLDecoder(strategy: .init(key: .convertFromSnakeCase)).decode(RawConfig.self, from: toml)
            } catch {
                throw ConfigError(key: "", message: "failed to parse TOML: \(error)")
            }
        }

        let hotkeys = try hotkeys(from: raw.hotkeys)
        let launcher = try launcher(from: raw.launcher)
        let clipboard = try clipboard(from: raw.clipboard)
        let applications = try applications(from: raw.applications, home: homeDirectory)
        let python = try python(from: raw.python, home: homeDirectory)
        let github = try github(from: raw.github)
        let snippets = try snippets(from: raw.snippets ?? [])
        return Config(
            hotkeys: hotkeys,
            launcher: launcher,
            applications: applications,
            clipboard: clipboard,
            python: python,
            github: github,
            snippets: snippets
        )
    }

    private static func hotkeys(from raw: RawConfig.Hotkeys?) throws -> Config.Hotkeys {
        var registered: [(key: String, combo: KeyCombo)] = []
        func hotkey(_ text: String?, key: String) throws -> KeyCombo? {
            guard let text else { return nil }
            let combo: KeyCombo
            do {
                combo = try KeyCombo(parsing: text)
            } catch let error as KeyComboError {
                throw ConfigError(key: key, message: error.description)
            }
            if let existing = registered.first(where: { $0.combo == combo }) {
                throw ConfigError(key: key, message: "same key combination as \(existing.key)")
            }
            registered.append((key, combo))
            return combo
        }

        var modes: [LauncherMode: KeyCombo] = [:]
        for mode in LauncherMode.allCases {
            let text = raw?[mode] ?? (mode == .root ? defaultLauncherHotkey : nil)
            if let combo = try hotkey(text, key: "hotkeys.\(mode.hotkeyName)") {
                modes[mode] = combo
            }
        }
        var window: [WindowCommand: KeyCombo] = [:]
        for command in WindowCommand.allCases {
            if let combo = try hotkey(raw?.window?[command], key: "hotkeys.window.\(command.rawValue)") {
                window[command] = combo
            }
        }
        return Config.Hotkeys(modes: modes, window: window)
    }

    private static func launcher(from raw: RawConfig.Launcher?) throws -> Config.Launcher {
        let maxResults = raw?.maxResults ?? defaultMaxResults
        guard maxResults >= 1 else { throw ConfigError(key: "launcher.max_results", message: "must be 1 or greater") }
        let inputSource = raw?.inputSource
        if let inputSource, inputSource.isEmpty {
            throw ConfigError(key: "launcher.input_source", message: "must not be empty")
        }
        var position = LauncherPosition.center
        if let rawPosition = raw?.position {
            guard let parsed = LauncherPosition(rawValue: rawPosition) else {
                let names = LauncherPosition.allCases.map(\.rawValue).joined(separator: ", ")
                throw ConfigError(key: "launcher.position", message: "must be one of \(names)")
            }
            position = parsed
        }
        return Config.Launcher(
            maxResults: maxResults,
            inputSource: inputSource,
            position: position,
            hideFromCapture: raw?.hideFromCapture ?? true
        )
    }

    private static func clipboard(from raw: RawConfig.Clipboard?) throws -> Config.Clipboard {
        let maxItems = raw?.maxItems ?? defaultClipboardMaxItems
        guard maxItems >= 1 else { throw ConfigError(key: "clipboard.max_items", message: "must be 1 or greater") }
        let disabledApplications = raw?.disabledApplications ?? defaultClipboardDisabledApplications
        try requireNonEmpty(disabledApplications, key: "clipboard.disabled_applications")
        let rewrites = try rewrites(from: raw?.rewrites ?? [])
        return Config.Clipboard(
            maxItems: maxItems,
            disabledApplications: disabledApplications,
            rewrites: rewrites,
            persist: raw?.persist ?? true
        )
    }

    private static func applications(from raw: RawConfig.Applications?, home: String) throws -> Config.Applications {
        let excludedDirectories = raw?.excludedDirectories ?? []
        try requireNonEmpty(excludedDirectories, key: "applications.excluded_directories")
        let aliases = raw?.aliases ?? [:]
        // 辞書の列挙順は実行ごとに変わるので、誤りが複数あっても同じエラーを報告するように名前順で調べる
        for name in aliases.keys.sorted() {
            guard !name.isEmpty else {
                throw ConfigError(key: "applications.aliases", message: "application name must not be empty")
            }
            try requireNonEmpty(aliases[name] ?? [], key: "applications.aliases.\(name)")
        }
        return Config.Applications(
            directories: (raw?.directories ?? defaultApplicationDirectories).map { expandTilde($0, home: home) },
            excludedDirectories: excludedDirectories.map { expandTilde($0, home: home) },
            aliases: aliases
        )
    }

    private static func python(from raw: RawConfig.Python?, home: String) throws -> Config.Python {
        let path = expandTilde(raw?.path ?? defaultPythonPath, home: home)
        guard !path.isEmpty else { throw ConfigError(key: "python.path", message: "must not be empty") }
        return Config.Python(path: path)
    }

    private static func github(from raw: RawConfig.GitHub?) throws -> Config.GitHub {
        let interval = raw?.interval ?? defaultGitHubInterval
        guard interval >= 10 else { throw ConfigError(key: "github.interval", message: "must be 10 or greater") }
        var enterpriseAPI = raw?.enterpriseApi
        if let api = enterpriseAPI {
            guard !api.isEmpty else { throw ConfigError(key: "github.enterprise_api", message: "must not be empty") }
            guard api.hasPrefix("https://") else {
                throw ConfigError(key: "github.enterprise_api", message: "must start with https://")
            }
            var trimmed = api
            while trimmed.hasSuffix("/") { trimmed.removeLast() }
            enterpriseAPI = trimmed
        }
        return Config.GitHub(interval: interval, enterpriseAPI: enterpriseAPI)
    }

    private static func snippets(from raw: [RawConfig.Snippet]) throws -> [Snippet] {
        try raw.enumerated().map { index, rawSnippet in
            guard let name = rawSnippet.name, !name.isEmpty else {
                throw ConfigError(key: "snippets[\(index)].name", message: "is required")
            }
            guard let body = rawSnippet.body else {
                throw ConfigError(key: "snippets[\(index)].body", message: "is required")
            }
            return Snippet(name: name, keywords: rawSnippet.keywords ?? [], body: body)
        }
    }
}

extension ConfigLoader {
    private static func rewrites(from raw: [RawConfig.Rewrite]) throws -> [ClipboardRewriteRule] {
        try raw.enumerated().map { index, rule in
            let key = "clipboard.rewrites[\(index)]"
            guard let applications = rule.applications, !applications.isEmpty else {
                throw ConfigError(key: "\(key).applications", message: "is required")
            }
            try requireNonEmpty(applications, key: "\(key).applications")
            if let names = rule.stripQueryParameters {
                guard !names.isEmpty else {
                    throw ConfigError(key: "\(key).strip_query_parameters", message: "must not be empty")
                }
                try requireNonEmpty(names, key: "\(key).strip_query_parameters")
            }
            if let pattern = rule.pattern {
                guard !pattern.isEmpty else { throw ConfigError(key: "\(key).pattern", message: "must not be empty") }
                guard (try? NSRegularExpression(pattern: pattern)) != nil else {
                    throw ConfigError(key: "\(key).pattern", message: "is not a valid regular expression")
                }
            } else if rule.replacement != nil {
                throw ConfigError(key: "\(key).replacement", message: "requires pattern")
            }
            guard rule.stripQueryParameters != nil || rule.pattern != nil else {
                throw ConfigError(key: key, message: "must have strip_query_parameters or pattern")
            }
            return ClipboardRewriteRule(
                applications: applications,
                stripQueryParameters: rule.stripQueryParameters ?? [],
                pattern: rule.pattern,
                replacement: rule.replacement ?? ""
            )
        }
    }

    private static func requireNonEmpty(_ values: [String], key: String) throws {
        for (index, value) in values.enumerated() where value.isEmpty {
            throw ConfigError(key: "\(key)[\(index)]", message: "must not be empty")
        }
    }

    static func expandTilde(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        return path
    }
}

// TOML の形をそのまま写した型。欠けているキーの検出と行番号なしの分かりやすいエラーのために全て Optional にする。
// TOML の snake_case のキーは decoder が camelCase に直してから照合する
private struct RawConfig: Decodable {
    var hotkeys: Hotkeys?
    var launcher: Launcher?
    var applications: Applications?
    var clipboard: Clipboard?
    var python: Python?
    var github: GitHub?
    var snippets: [Snippet]?

    struct Hotkeys: Decodable {
        var launcher: String?
        var clipboard: String?
        var snippets: String?
        var python: String?
        var convert: String?
        var window: Window?

        subscript(mode: LauncherMode) -> String? {
            switch mode {
            case .root: launcher
            case .clipboard: clipboard
            case .snippets: snippets
            case .python: python
            case .convert: convert
            }
        }

        struct Window: Decodable {
            var left: String?
            var right: String?
            var up: String?
            var down: String?
            var maximize: String?
            var nextDisplay: String?

            subscript(command: WindowCommand) -> String? {
                switch command {
                case .left: left
                case .right: right
                case .up: up
                case .down: down
                case .maximize: maximize
                case .nextDisplay: nextDisplay
                }
            }
        }
    }

    struct Launcher: Decodable {
        var maxResults: Int?
        var inputSource: String?
        var position: String?
        var hideFromCapture: Bool?
    }

    struct Applications: Decodable {
        var directories: [String]?
        var excludedDirectories: [String]?
        var aliases: [String: [String]]?
    }

    struct Clipboard: Decodable {
        var maxItems: Int?
        var disabledApplications: [String]?
        var rewrites: [Rewrite]?
        var persist: Bool?
    }

    struct Rewrite: Decodable {
        var applications: [String]?
        var stripQueryParameters: [String]?
        var pattern: String?
        var replacement: String?
    }

    struct Python: Decodable {
        var path: String?
    }

    struct GitHub: Decodable {
        var interval: Int?
        // enterprise_api は enterpriseApi に直されるので、API とは綴れない
        var enterpriseApi: String?
    }

    struct Snippet: Decodable {
        var name: String?
        var keywords: [String]?
        var body: String?
    }
}
