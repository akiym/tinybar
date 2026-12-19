import AppKit
import TinybarCore
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var config = ConfigLoader.defaultConfig(homeDirectory: NSHomeDirectory())
    private static let convertClipboardLimit = 256 * 1024
    private let logger = Logger(category: "app")
    private let hotkeys = HotkeyManager()
    private var hotkeyFailures: [String] = []
    private let launcher = LauncherController()
    private var applications: [ApplicationEntry] = []
    private var storage: DataStorage!
    private var clipboardStore: ClipboardStore!
    private var clipboardWatcher: ClipboardWatcher!
    private let windowManager = WindowManager()
    private var configWatcher: ConfigWatcher!
    private var controlServer: ControlServer!
    private let clipboardLogger = Logger(category: "clipboard")
    private let launcherLogger = Logger(category: "launcher")
    private let githubItem = GitHubStatusItem(service: GitHubNotificationService(client: URLSessionGitHubClient()))
    private let clipboardPauseItem = ClipboardPauseStatusItem()
    private var lastConfigText = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try AppPaths.prepare()
        } catch {
            logger.error("Failed to prepare config and data directories", error)
        }
        do {
            try loadConfig()
        } catch {
            Alerts.show(title: "Failed to load config", message: "\(error)")
        }
        storage = DataStorage.load()
        clipboardStore = ClipboardStore(store: nil, maxItems: config.clipboard.maxItems)
        clipboardWatcher = ClipboardWatcher { [weak self] text in self?.clipboardStore.insert(text) }
        clipboardWatcher.start()
        clipboardPauseItem.onResume = { [weak self] in self?.setClipboardPaused(false) }
        let queryHistory = QueryHistoryStore(store: storage.makeStore(AppPaths.queryHistory))
        queryHistory.onSaveError = { [launcherLogger] error in
            launcherLogger.error("Failed to save query history", error)
        }
        launcher.model.queryHistory = queryHistory
        let selectionHistory = SelectionHistoryStore(store: storage.makeStore(AppPaths.selectionHistory))
        selectionHistory.onSaveError = { [launcherLogger] error in
            launcherLogger.error("Failed to save selection history", error)
        }
        launcher.model.selectionHistory = selectionHistory
        Accessibility.promptIfNeeded()

        launcher.onExecute = { [weak self] action, previousApp in self?.execute(action, previousApp: previousApp) }
        launcher.model.onDeleteClipboardItem = { [weak self] item in self?.clipboardStore.remove(item) }

        applyConfig()
        configWatcher = ConfigWatcher(directory: AppPaths.configDirectory, file: AppPaths.configFile) { [weak self] in
            self?.reloadConfigOrAlert()
        }
        configWatcher.start()
        controlServer = ControlServer(path: AppPaths.controlSocket.path) { [weak self] request in
            self?.handleControl(request) ?? .error("tinybar is shutting down")
        }
        do {
            try controlServer.start()
        } catch {
            logger.error("Failed to start control socket", error)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controlServer?.stop()
        clipboardStore.save()
    }

    /// 失敗時は現在の設定を維持して throw する。本文が前回と同じなら読み直さず false を返して再適用を避ける。
    /// force は明示的な再読込用で、同じ本文でも読み直して再適用させる(登録に失敗したホットキーの再試行など)
    @discardableResult
    private func loadConfig(force: Bool = false) throws -> Bool {
        do {
            let text = try AppPaths.readConfigText()
            guard force || text != lastConfigText else { return false }
            lastConfigText = text
            config = try ConfigLoader.load(toml: text, homeDirectory: NSHomeDirectory())
            return true
        } catch {
            logger.error("Failed to load config", error)
            throw error
        }
    }

    func reloadConfig(force: Bool = false) throws {
        if try loadConfig(force: force) {
            applyConfig()
        }
    }

    /// ファイル監視からの再読込。失敗はアラートで知らせる
    func reloadConfigOrAlert() {
        do {
            try reloadConfig()
        } catch {
            Alerts.show(title: "Failed to load config", message: "\(error)")
        }
    }

    /// CLI (`tinybar reload` / `tinybar accessibility`) からの要求。失敗はアラートではなく応答で返す
    func handleControl(_ request: ControlRequest) -> ControlResponse {
        switch request {
        case .reload:
            do {
                try reloadConfig(force: true)
                return .ok("reloaded")
            } catch {
                return .error("failed to load config: \(error)")
            }
        case .accessibility:
            return Accessibility.isTrusted ? .ok("granted") : .error(Accessibility.notGrantedMessage)
        }
    }

    func applyConfig() {
        registerHotkeys()
        clipboardStore.applyMaxItems(config.clipboard.maxItems)
        applyClipboardPersistence()
        clipboardWatcher.disabledApplications = Set(config.clipboard.disabledApplications)
        clipboardWatcher.rewriter = ClipboardRewriter(rules: config.clipboard.rewrites)
        launcher.model.evaluator = SafeEvaluator(pythonPath: config.python.path)
        launcher.model.position = config.launcher.position
        launcher.hidesFromCapture = config.launcher.hideFromCapture
        applyLauncherInputSource()
        updateResolver()
        rescanApplications()
        githubItem.configure(config.github)
    }

    /// persist=false のときは状態の変化に関係なく毎回消す。起動時点で既に false でも、前の版が残したファイルを残さないため
    private func applyClipboardPersistence() {
        if config.clipboard.persist {
            guard !clipboardStore.isPersistent else { return }
            clipboardStore.store = storage.makeStore(AppPaths.clipboard)
            return
        }
        if clipboardStore.isPersistent {
            clipboardStore.store = nil
        }
        for failure in AppPaths.clipboard.removeAll() {
            clipboardLogger.error("Failed to remove \(failure.url.lastPathComponent)", failure.error)
        }
    }

    private func applyLauncherInputSource() {
        launcher.inputSourceID = config.launcher.inputSource
        guard let id = config.launcher.inputSource, InputSourceSwitcher.find(id: id) == nil else { return }
        let candidates = InputSourceSwitcher.enabledSourceIDs().map { "  " + $0 }.joined(separator: "\n")
        Alerts.show(
            title: "Input source for launcher.input_source not found",
            message: "\(id) is not enabled or does not exist. Enabled input source IDs:\n\(candidates)"
        )
    }

    func showLauncher(mode: LauncherMode) {
        launcher.model.clipboardItems = clipboardStore.items
        if mode == .convert {
            let text = NSPasteboard.general.string(forType: .string)
            // 巨大なクリップボードを毎回全関数で変換するとメインスレッドが止まるので、既定入力には使わない
            launcher.model.clipboardText = text.flatMap { $0.utf8.count <= Self.convertClipboardLimit ? $0 : nil }
        }
        launcher.toggle(mode: mode)
    }

    func rescanApplications() {
        let directories = config.applications.directories
        let excluded = config.applications.excludedDirectories
        Task {
            let entries = await Task.detached { ApplicationCatalog.scan(directories: directories, excluding: excluded) }
                .value
            self.applications = entries
            self.updateResolver()
        }
    }

    func perform(_ command: Command) {
        switch command {
        case .python: showLauncher(mode: .python)
        case .convert: showLauncher(mode: .convert)
        case .rescanApplications: rescanApplications()
        case .pauseClipboard: setClipboardPaused(true)
        case .resumeClipboard: setClipboardPaused(false)
        }
    }

    /// Command とメニューバーの目印の両方からここを通す。watcher の状態・目印・候補の出し分けを揃えるため
    func setClipboardPaused(_ paused: Bool) {
        clipboardWatcher.isPaused = paused
        if paused {
            clipboardPauseItem.show()
        } else {
            clipboardPauseItem.hide()
        }
        updateResolver()
    }

    private func registerHotkeys() {
        hotkeys.unregisterAll()
        hotkeyFailures = []
        for mode in LauncherMode.allCases {
            bind(config.hotkeys.modes[mode], name: mode.hotkeyName) { [weak self] in self?.showLauncher(mode: mode) }
        }
        for command in WindowCommand.allCases {
            bind(config.hotkeys.window[command], name: "window.\(command.rawValue)") { [weak self] in
                self?.windowManager.perform(command)
            }
        }
        if !hotkeyFailures.isEmpty {
            Alerts.show(title: "Failed to register hotkeys", message: hotkeyFailures.joined(separator: "\n"))
        }
    }

    private func bind(_ combo: KeyCombo?, name: String, action: @escaping @MainActor () -> Void) {
        guard let combo else { return }
        if !hotkeys.register(combo, handler: action) {
            hotkeyFailures.append("\(name) (\(combo.description))")
        }
    }

    private func updateResolver() {
        let hidden: Command = clipboardWatcher?.isPaused == true ? .pauseClipboard : .resumeClipboard
        launcher.model.resolver = QueryResolver(
            applications: applications,
            snippets: config.snippets,
            applicationAliases: config.applications.aliases,
            commands: Command.allCases.filter { $0 != hidden },
            maxResults: config.launcher.maxResults
        )
    }

    private func execute(_ action: LauncherAction, previousApp: NSRunningApplication?) {
        switch action {
        case .copy(let text):
            Paster.copy(text)
        case .paste(let text):
            Task { await Paster.paste(text, into: previousApp) }
        case .open(let app):
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration())
        case .command(let command):
            perform(command)
        }
    }
}
