import AppKit
import TinybarCore
import os

@MainActor
final class GitHubStatusItem: NSObject {
    private let logger = Logger(category: "github")
    private let service: GitHubNotificationService
    private var statusItem: NSStatusItem?
    private var accounts: [GitHubAccount] = []
    private var timer: Timer?
    private var isFetching = false
    private var needsRefetch = false
    // 再設定前に始まった取得の結果で、外した status item を作り直したり古いメニューを出したりしないため
    private var generation = 0
    private var lastRefusal: String?

    init(service: GitHubNotificationService) {
        self.service = service
        super.init()
    }

    /// 呼ばれるたびに Keychain の token を読み直す。token を入れ替えたあと `tinybar reload` で反映できるのはこのため
    func configure(_ config: Config.GitHub) {
        let resolved = GitHubAccount.accounts(
            githubToken: secret(.github),
            enterpriseSecret: secret(.enterprise),
            enterpriseAPI: config.enterpriseAPI
        )
        if let warning = resolved.warning {
            logger.error("\(warning, privacy: .public)")
        }
        reportRefusal(resolved.refusal)
        if resolved.accounts.isEmpty {
            logger.info("No GitHub token in Keychain; notifications disabled")
        }
        configure(accounts: resolved.accounts, interval: TimeInterval(config.interval))
    }

    /// token を送らなかった理由を知らせる。設定を保存するたびに同じアラートを出さないよう、文面が変わったときだけ出す
    private func reportRefusal(_ refusal: String?) {
        defer { lastRefusal = refusal }
        guard let refusal, refusal != lastRefusal else { return }
        logger.error("\(refusal, privacy: .public)")
        Alerts.show(title: "GitHub Enterprise token was not used", message: refusal)
    }

    /// accounts が空なら status item を外す
    private func configure(accounts: [GitHubAccount], interval: TimeInterval) {
        self.accounts = accounts
        generation += 1
        isFetching = false
        needsRefetch = false
        timer?.invalidate()
        timer = nil
        guard !accounts.isEmpty else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        timer = Timer.scheduledTimer(
            timeInterval: interval, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        refresh()
    }

    // 起動のたびにアラートを出すと邪魔なので、Keychain の失敗はログに留める
    private func secret(_ kind: GitHubAccount.Kind) -> String? {
        do {
            guard let value = try KeychainStore.shared.get(kind.secretName), !value.isEmpty else { return nil }
            return value
        } catch {
            logger.error("Failed to read \(kind.secretName) from Keychain", error)
            return nil
        }
    }

    private func refresh() {
        guard !accounts.isEmpty else { return }
        // 取得中に来た要求は 1 回にまとめ、今の取得が終わってから走らせる
        if isFetching {
            needsRefetch = true
            return
        }
        isFetching = true
        let service = service
        let accounts = accounts
        let generation = generation
        Task {
            let menu = await service.fetchMenu(accounts: accounts)
            guard generation == self.generation else { return }
            isFetching = false
            render(menu)
            if needsRefetch {
                needsRefetch = false
                refresh()
            }
        }
    }

    @objc private func tick() {
        refresh()
    }

    private func render(_ menu: GitHubMenu) {
        guard menu.notificationCount > 0 || menu.hasError else {
            statusItem?.isVisible = false
            return
        }
        let item = statusItem ?? makeStatusItem()
        item.isVisible = true
        item.button?.attributedTitle = NSAttributedString(
            string: "●",
            attributes: [
                .foregroundColor: NSColor(hex: menu.indicatorColor),
                .font: NSFont.menuBarFont(ofSize: 0),
            ])

        let nsMenu = NSMenu()
        nsMenu.autoenablesItems = false
        for entry in menu.entries {
            switch entry {
            case .separator:
                nsMenu.addItem(.separator())
            case .item(let model):
                nsMenu.addItem(
                    menuItem(title: model.title, color: model.color, symbol: model.symbol, action: model.action))
                if let alternate = model.alternate {
                    let alternateItem = menuItem(
                        title: alternate.title, color: nil, symbol: alternate.symbol, action: alternate.action)
                    alternateItem.isAlternate = true
                    alternateItem.keyEquivalentModifierMask = [.option]
                    nsMenu.addItem(alternateItem)
                }
            }
        }
        item.menu = nsMenu
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        return item
    }

    private func menuItem(title: String, color: String?, symbol: MenuSymbol?, action: MenuAction?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(menuItemClicked(_:)), keyEquivalent: "")
        item.target = self
        item.isEnabled = action != nil
        item.representedObject = action
        if let color {
            item.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: NSColor(hex: color),
                    .font: NSFont.menuFont(ofSize: 0),
                ])
        }
        if let symbol, let image = NSImage(systemSymbolName: symbol.name, accessibilityDescription: nil) {
            if let symbolColor = symbol.color {
                item.image = image.withSymbolConfiguration(.init(paletteColors: [NSColor(hex: symbolColor)]))
            } else {
                item.image = image
            }
        }
        return item
    }

    @objc private func menuItemClicked(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? MenuAction else { return }
        switch action {
        case .openURL(let url):
            NSWorkspace.shared.open(url)
        case .markRepositoryRead(let account, let repository):
            run("mark \(repository) as read") { service in
                try await service.markRepositoryRead(account, repository: repository)
            }
        case .markThreadRead(let account, let threadURL):
            run("mark \(threadURL.absoluteString) as read") { service in
                try await service.markThreadRead(account, threadURL: threadURL)
            }
        }
    }

    private func run(_ label: String, _ operation: @escaping @Sendable (GitHubNotificationService) async throws -> Void)
    {
        let service = service
        Task {
            do {
                try await operation(service)
            } catch {
                logger.error("Failed to \(label)", error)
            }
            refresh()
        }
    }
}

extension NSColor {
    fileprivate convenience init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
