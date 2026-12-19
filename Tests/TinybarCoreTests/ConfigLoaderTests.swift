import Testing

@testable import TinybarCore

@Suite struct ConfigLoaderTests {
    let home = "/Users/test"

    @Test func emptyFileYieldsDefaults() throws {
        let config = try ConfigLoader.load(toml: "", homeDirectory: home)
        #expect(config == ConfigLoader.defaultConfig(homeDirectory: home))
        #expect(config.hotkeys.modes[.root] == (try KeyCombo(parsing: "opt+space")))
        #expect(config.hotkeys.modes[.clipboard] == nil)
        #expect(config.hotkeys.window.isEmpty)
        #expect(config.launcher.maxResults == 8)
        #expect(config.clipboard.maxItems == 200)
        #expect(config.clipboard.disabledApplications == ["com.apple.keychainaccess", "com.apple.Passwords"])
        #expect(config.clipboard.persist)
        #expect(
            config.applications.directories == ["/Applications", "/System/Applications", "/Users/test/Applications"])
        #expect(config.snippets.isEmpty)
        #expect(config.hotkeys.modes[.python] == nil)
        #expect(config.hotkeys.modes[.convert] == nil)
        #expect(config.python.path == "/usr/bin/python3")
        #expect(config.launcher.inputSource == nil)
        #expect(config.github.interval == 60)
        #expect(config.github.enterpriseAPI == nil)
    }

    @Test func whitespaceOnlyFileYieldsDefaults() throws {
        for toml in ["\u{3000}\n", "\r", " \u{00A0}\n"] {
            #expect(
                try ConfigLoader.load(toml: toml, homeDirectory: home)
                    == ConfigLoader.defaultConfig(homeDirectory: home))
        }
    }

    // 雛形と省略時の既定がずれると、生成された config を消したときに挙動が変わってしまう
    @Test func defaultTOMLMatchesDefaultConfig() throws {
        let config = try ConfigLoader.load(toml: ConfigLoader.defaultTOML, homeDirectory: home)
        #expect(config == ConfigLoader.defaultConfig(homeDirectory: home))
    }

    @Test func parsesEverySection() throws {
        let toml = """
            [hotkeys]
            launcher = "cmd+space"
            clipboard = "cmd+shift+v"

            [hotkeys.window]
            left = "ctrl+opt+left"
            next_display = "ctrl+opt+n"

            [launcher]
            max_results = 5

            [applications]
            directories = ["~/Apps", "/opt/apps"]

            [clipboard]
            max_items = 50
            disabled_applications = ["com.example.vault"]

            [github]
            interval = 120
            enterprise_api = "https://ghe.example.test/api/v3/"

            [[snippets]]
            name = "sig"
            keywords = ["signature", "sign"]
            body = \"\"\"
            --
            akiym
            \"\"\"

            [[snippets]]
            name = "addr"
            body = "Tokyo"
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(config.hotkeys.modes[.root] == (try KeyCombo(parsing: "cmd+space")))
        #expect(config.hotkeys.modes[.clipboard] == (try KeyCombo(parsing: "cmd+shift+v")))
        #expect(config.hotkeys.modes[.snippets] == nil)
        #expect(
            config.hotkeys.window == [
                .left: try KeyCombo(parsing: "ctrl+opt+left"),
                .nextDisplay: try KeyCombo(parsing: "ctrl+opt+n"),
            ])
        #expect(config.launcher.maxResults == 5)
        #expect(config.applications.directories == ["/Users/test/Apps", "/opt/apps"])
        #expect(config.clipboard.maxItems == 50)
        #expect(config.clipboard.disabledApplications == ["com.example.vault"])
        #expect(config.github.interval == 120)
        #expect(config.github.enterpriseAPI == "https://ghe.example.test/api/v3")
        #expect(
            config.snippets == [
                Snippet(name: "sig", keywords: ["signature", "sign"], body: "--\nakiym\n"),
                Snippet(name: "addr", keywords: [], body: "Tokyo"),
            ])
    }

    @Test func rewritesDefaultToEmpty() throws {
        #expect(try ConfigLoader.load(toml: "", homeDirectory: home).clipboard.rewrites.isEmpty)
        #expect(try ConfigLoader.load(toml: ConfigLoader.defaultTOML, homeDirectory: home).clipboard.rewrites.isEmpty)
    }

    @Test func parsesClipboardRewrites() throws {
        let toml = """
            [clipboard]
            max_items = 10

            [[clipboard.rewrites]]
            applications = ["com.openai.chat"]
            strip_query_parameters = ["utm_source"]

            [[clipboard.rewrites]]
            applications = ["com.example.a", "com.example.b"]
            pattern = "\\\\s+$"

            [[clipboard.rewrites]]
            applications = ["com.example.c"]
            pattern = "^(\\\\w+)$"
            replacement = "$1!"
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(config.clipboard.maxItems == 10)
        #expect(
            config.clipboard.rewrites == [
                ClipboardRewriteRule(applications: ["com.openai.chat"], stripQueryParameters: ["utm_source"]),
                ClipboardRewriteRule(applications: ["com.example.a", "com.example.b"], pattern: "\\s+$"),
                ClipboardRewriteRule(applications: ["com.example.c"], pattern: "^(\\w+)$", replacement: "$1!"),
            ])
    }

    @Test func rejectsInvalidClipboardRewrites() {
        func load(_ rule: String) throws {
            _ = try ConfigLoader.load(toml: "[[clipboard.rewrites]]\n\(rule)\n", homeDirectory: home)
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].applications", message: "is required")) {
            try load("strip_query_parameters = [\"utm_source\"]")
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].applications", message: "is required")) {
            try load("applications = []\nstrip_query_parameters = [\"utm_source\"]")
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].applications[1]", message: "must not be empty")) {
            try load("applications = [\"com.example.a\", \"\"]\nstrip_query_parameters = [\"utm_source\"]")
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].strip_query_parameters", message: "must not be empty"))
        {
            try load("applications = [\"com.example.a\"]\nstrip_query_parameters = []")
        }
        #expect(
            throws: ConfigError(key: "clipboard.rewrites[0].strip_query_parameters[0]", message: "must not be empty")
        ) {
            try load("applications = [\"com.example.a\"]\nstrip_query_parameters = [\"\"]")
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].pattern", message: "must not be empty")) {
            try load("applications = [\"com.example.a\"]\npattern = \"\"")
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].pattern", message: "is not a valid regular expression"))
        {
            try load("applications = [\"com.example.a\"]\npattern = \"(\"")
        }
        #expect(throws: ConfigError(key: "clipboard.rewrites[0].replacement", message: "requires pattern")) {
            try load(
                "applications = [\"com.example.a\"]\nstrip_query_parameters = [\"utm_source\"]\nreplacement = \"x\"")
        }
        #expect(
            throws: ConfigError(key: "clipboard.rewrites[0]", message: "must have strip_query_parameters or pattern")
        ) {
            try load("applications = [\"com.example.a\"]")
        }
        #expect(
            throws: ConfigError(key: "clipboard.rewrites[1]", message: "must have strip_query_parameters or pattern")
        ) {
            _ = try ConfigLoader.load(
                toml:
                    "[[clipboard.rewrites]]\napplications = [\"a\"]\npattern = \"x\"\n[[clipboard.rewrites]]\napplications = [\"b\"]\n",
                homeDirectory: home
            )
        }
    }

    @Test func rejectsGitHubIntervalBelowTen() {
        #expect(throws: ConfigError(key: "github.interval", message: "must be 10 or greater")) {
            try ConfigLoader.load(toml: "[github]\ninterval = 9\n", homeDirectory: home)
        }
    }

    @Test func rejectsNonHTTPSEnterpriseAPI() {
        #expect(throws: ConfigError(key: "github.enterprise_api", message: "must start with https://")) {
            try ConfigLoader.load(
                toml: "[github]\nenterprise_api = \"http://ghe.example.test/api/v3\"\n", homeDirectory: home)
        }
    }

    @Test func rejectsEmptyEnterpriseAPI() {
        #expect(throws: ConfigError(key: "github.enterprise_api", message: "must not be empty")) {
            try ConfigLoader.load(toml: "[github]\nenterprise_api = \"\"\n", homeDirectory: home)
        }
    }

    @Test func expandsOnlyLeadingTilde() throws {
        let toml = """
            [applications]
            directories = ["~", "~/A", "/Users/~foo", "~foo/bar"]
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(config.applications.directories == ["/Users/test", "/Users/test/A", "/Users/~foo", "~foo/bar"])
    }

    @Test func rejectsNonPositiveLimits() {
        #expect(throws: ConfigError(key: "launcher.max_results", message: "must be 1 or greater")) {
            try ConfigLoader.load(toml: "[launcher]\nmax_results = 0\n", homeDirectory: home)
        }
        #expect(throws: ConfigError(key: "clipboard.max_items", message: "must be 1 or greater")) {
            try ConfigLoader.load(toml: "[clipboard]\nmax_items = -1\n", homeDirectory: home)
        }
    }

    @Test func emptyDisabledApplicationsDisablesNothing() throws {
        let config = try ConfigLoader.load(toml: "[clipboard]\ndisabled_applications = []\n", homeDirectory: home)
        #expect(config.clipboard.disabledApplications.isEmpty)
    }

    @Test func defaultsToNoExcludedDirectories() throws {
        let config = try ConfigLoader.load(toml: "", homeDirectory: home)
        #expect(config.applications.excludedDirectories.isEmpty)
    }

    @Test func expandsTildeInExcludedDirectories() throws {
        let toml = """
            [applications]
            excluded_directories = ["~/Applications/Chrome Apps.localized", "/opt/skip"]
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(
            config.applications.excludedDirectories == ["/Users/test/Applications/Chrome Apps.localized", "/opt/skip"])
    }

    @Test func rejectsEmptyExcludedDirectory() {
        #expect(throws: ConfigError(key: "applications.excluded_directories[0]", message: "must not be empty")) {
            try ConfigLoader.load(toml: "[applications]\nexcluded_directories = [\"\"]\n", homeDirectory: home)
        }
    }

    @Test func defaultsToNoApplicationAliases() throws {
        let config = try ConfigLoader.load(toml: "", homeDirectory: home)
        #expect(config.applications.aliases.isEmpty)
    }

    @Test func parsesApplicationAliases() throws {
        let toml = """
            [applications.aliases]
            "1Password" = ["pw", "pass"]
            "Visual Studio Code" = ["vsc"]
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(config.applications.aliases == ["1Password": ["pw", "pass"], "Visual Studio Code": ["vsc"]])
    }

    // decoder の snake_case 変換がアプリ名に及ぶと、表示名と一致しなくなって別名が効かなくなる
    @Test func applicationAliasNamesKeepUnderscores() throws {
        let config = try ConfigLoader.load(
            toml: "[applications.aliases]\n\"my_app\" = [\"m\"]\n", homeDirectory: home)
        #expect(config.applications.aliases == ["my_app": ["m"]])
    }

    @Test func rejectsEmptyApplicationAlias() {
        #expect(throws: ConfigError(key: "applications.aliases.1Password[1]", message: "must not be empty")) {
            try ConfigLoader.load(
                toml: "[applications.aliases]\n\"1Password\" = [\"pw\", \"\"]\n", homeDirectory: home)
        }
    }

    @Test func rejectsEmptyApplicationAliasName() {
        #expect(throws: ConfigError(key: "applications.aliases", message: "application name must not be empty")) {
            try ConfigLoader.load(toml: "[applications.aliases]\n\"\" = [\"pw\"]\n", homeDirectory: home)
        }
    }

    @Test func rejectsEmptyDisabledApplication() {
        #expect(throws: ConfigError(key: "clipboard.disabled_applications[1]", message: "must not be empty")) {
            try ConfigLoader.load(
                toml: "[clipboard]\ndisabled_applications = [\"com.example.a\", \"\"]\n", homeDirectory: home)
        }
    }

    @Test func rejectsInvalidHotkey() {
        #expect(throws: ConfigError(key: "hotkeys.window.left", message: KeyComboError.unknownKey("foo").description)) {
            try ConfigLoader.load(toml: "[hotkeys.window]\nleft = \"cmd+foo\"\n", homeDirectory: home)
        }
    }

    @Test func rejectsDuplicateHotkeys() {
        let toml = """
            [hotkeys]
            launcher = "opt+space"
            clipboard = "option+space"
            """
        #expect(throws: ConfigError(key: "hotkeys.clipboard", message: "same key combination as hotkeys.launcher")) {
            try ConfigLoader.load(toml: toml, homeDirectory: home)
        }
    }

    @Test func parsesPythonAndConvertSettings() throws {
        let toml = """
            [hotkeys]
            python = "cmd+shift+x"
            convert = "cmd+shift+c"

            [python]
            path = "~/.pyenv/shims/python3"
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(config.hotkeys.modes[.python] == (try KeyCombo(parsing: "cmd+shift+x")))
        #expect(config.hotkeys.modes[.convert] == (try KeyCombo(parsing: "cmd+shift+c")))
        #expect(config.python.path == "/Users/test/.pyenv/shims/python3")
    }

    @Test func parsesLauncherInputSource() throws {
        let toml = """
            [launcher]
            input_source = "net.mtgto.inputmethod.macSKK.ascii"
            """
        let config = try ConfigLoader.load(toml: toml, homeDirectory: home)
        #expect(config.launcher.inputSource == "net.mtgto.inputmethod.macSKK.ascii")
    }

    @Test func rejectsEmptyLauncherInputSource() {
        #expect(throws: ConfigError(key: "launcher.input_source", message: "must not be empty")) {
            try ConfigLoader.load(toml: "[launcher]\ninput_source = \"\"\n", homeDirectory: home)
        }
    }

    @Test func defaultsLauncherPositionToCenter() throws {
        let config = try ConfigLoader.load(toml: "", homeDirectory: home)
        #expect(config.launcher.position == .center)
    }

    @Test func parsesLauncherPosition() throws {
        let config = try ConfigLoader.load(toml: "[launcher]\nposition = \"top\"\n", homeDirectory: home)
        #expect(config.launcher.position == .top)
    }

    @Test func rejectsUnknownLauncherPosition() {
        #expect(throws: ConfigError(key: "launcher.position", message: "must be one of center, top")) {
            try ConfigLoader.load(toml: "[launcher]\nposition = \"bottom\"\n", homeDirectory: home)
        }
    }

    @Test func defaultsLauncherHideFromCaptureToTrue() throws {
        let config = try ConfigLoader.load(toml: "", homeDirectory: home)
        #expect(config.launcher.hideFromCapture == true)
    }

    @Test func parsesLauncherHideFromCapture() throws {
        let config = try ConfigLoader.load(toml: "[launcher]\nhide_from_capture = false\n", homeDirectory: home)
        #expect(config.launcher.hideFromCapture == false)
    }

    @Test func rejectsEmptyPythonPath() {
        #expect(throws: ConfigError(key: "python.path", message: "must not be empty")) {
            try ConfigLoader.load(toml: "[python]\npath = \"\"\n", homeDirectory: home)
        }
    }

    @Test func rejectsConvertHotkeyDuplicatingOthers() {
        let toml = """
            [hotkeys]
            clipboard = "cmd+shift+v"
            convert = "cmd+shift+v"
            """
        #expect(throws: ConfigError(key: "hotkeys.convert", message: "same key combination as hotkeys.clipboard")) {
            try ConfigLoader.load(toml: toml, homeDirectory: home)
        }
    }

    @Test func rejectsSnippetWithoutNameOrBody() {
        #expect(throws: ConfigError(key: "snippets[0].name", message: "is required")) {
            try ConfigLoader.load(toml: "[[snippets]]\nbody = \"x\"\n", homeDirectory: home)
        }
        #expect(throws: ConfigError(key: "snippets[1].body", message: "is required")) {
            try ConfigLoader.load(
                toml: "[[snippets]]\nname = \"a\"\nbody = \"x\"\n[[snippets]]\nname = \"b\"\n", homeDirectory: home)
        }
    }

    @Test func reportsTOMLSyntaxErrorWithEmptyKey() {
        do {
            _ = try ConfigLoader.load(toml: "a = [", homeDirectory: home)
            Issue.record("expected an error")
        } catch let error as ConfigError {
            #expect(error.key == "")
            #expect(error.message.contains("TOML"))
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test func clipboardPersistCanBeDisabled() throws {
        let config = try ConfigLoader.load(toml: "[clipboard]\npersist = false\n", homeDirectory: home)
        #expect(!config.clipboard.persist)
    }

    // 誤りが複数あるときは、この並びで最初のセクションのエラーを報告する
    @Test func reportsFirstErrorInSectionOrder() {
        let sections: [(key: String, toml: String)] = [
            ("hotkeys.launcher", "[hotkeys]\nlauncher = \"cmd+foo\"\n"),
            ("launcher.max_results", "[launcher]\nmax_results = 0\n"),
            ("clipboard.max_items", "[clipboard]\nmax_items = 0\n"),
            ("applications.excluded_directories[0]", "[applications]\nexcluded_directories = [\"\"]\n"),
            ("python.path", "[python]\npath = \"\"\n"),
            ("github.interval", "[github]\ninterval = 1\n"),
            ("snippets[0].name", "[[snippets]]\nbody = \"x\"\n"),
        ]
        for index in sections.indices {
            // TOML 上の並びで決まっているのではないことも確かめるため、後ろのセクションほど先に書く
            let toml = sections[index...].reversed().map { $0.toml }.joined(separator: "\n")
            let error = #expect(throws: ConfigError.self) {
                try ConfigLoader.load(toml: toml, homeDirectory: home)
            }
            #expect(error?.key == sections[index].key)
        }
    }
}
