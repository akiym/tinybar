import Foundation

public struct GitHubMenu: Equatable, Sendable {
    /// 全アカウントの合計
    public var notificationCount: Int
    public var hasError: Bool
    public var entries: [MenuEntry]

    public init(notificationCount: Int, hasError: Bool, entries: [MenuEntry]) {
        self.notificationCount = notificationCount
        self.hasError = hasError
        self.entries = entries
    }

    /// メニューバーに出す "●" の色。未読があれば見出し行と同じ青、エラーだけなら灰色
    public var indicatorColor: String {
        notificationCount > 0 ? GitHubColor.accent : GitHubColor.muted
    }
}

extension GitHubMenu {
    /// 見出し行の下に、リポジトリ名の行とその未読を並べる。option を押している間は既読にする項目に替わる
    static func section(account: GitHubAccount, rows: [NotificationRow]) -> [MenuEntry] {
        let label = account.kind.label
        let inbox = MenuAction.openURL(account.webBase.appendingPathComponent("notifications"))
        guard !rows.isEmpty else {
            return [
                .item(MenuItem(title: "\(label): no unread notifications", color: GitHubColor.muted, action: inbox))
            ]
        }

        // API は更新の新しい順に返す。リポジトリは最初に現れた順に並べ、最近動いたものを上に置く
        var repositories: [String] = []
        var grouped: [String: [NotificationRow]] = [:]
        for row in rows {
            if grouped[row.repository] == nil { repositories.append(row.repository) }
            grouped[row.repository, default: []].append(row)
        }

        var entries: [MenuEntry] = [
            .item(MenuItem(title: "\(label): \(rows.count) unread", color: GitHubColor.accent, action: inbox))
        ]
        for repository in repositories {
            let group = grouped[repository] ?? []
            entries.append(
                .item(
                    MenuItem(
                        title: repository,
                        alternate: MenuItem.Alternate(
                            title: "Mark all \(group.count) in \(repository) as read",
                            action: .markRepositoryRead(account: account, repository: repository))
                    )))
            for row in group {
                entries.append(
                    .item(
                        MenuItem(
                            title: row.title,
                            symbol: row.symbol,
                            action: row.link.map(MenuAction.openURL),
                            alternate: MenuItem.Alternate(
                                title: "Mark as read: \(row.title)",
                                symbol: row.symbol,
                                action: .markThreadRead(account: account, threadURL: row.threadURL))
                        )))
            }
        }
        return entries
    }

    static func failure(account: GitHubAccount, error: any Error) -> MenuEntry {
        .item(MenuItem(title: "\(account.kind.label): failed to fetch (\(error))", color: GitHubColor.muted))
    }
}

/// status item のメニューを AppKit に依存せず表した純データ
public enum MenuEntry: Equatable, Sendable {
    case separator
    case item(MenuItem)
}

public struct MenuItem: Equatable, Sendable {
    public var title: String
    /// "#RRGGBB"。nil なら既定色
    public var color: String?
    public var symbol: MenuSymbol?
    /// nil ならクリック不可
    public var action: MenuAction?
    /// option を押している間に差し替わる項目
    public var alternate: Alternate?

    public init(
        title: String, color: String? = nil, symbol: MenuSymbol? = nil, action: MenuAction? = nil,
        alternate: Alternate? = nil
    ) {
        self.title = title
        self.color = color
        self.symbol = symbol
        self.action = action
        self.alternate = alternate
    }

    public struct Alternate: Equatable, Sendable {
        public var title: String
        public var symbol: MenuSymbol?
        public var action: MenuAction

        public init(title: String, symbol: MenuSymbol? = nil, action: MenuAction) {
            self.title = title
            self.symbol = symbol
            self.action = action
        }
    }
}

public struct MenuSymbol: Equatable, Sendable {
    /// SF Symbols の名前
    public var name: String
    /// "#RRGGBB"。nil ならテンプレート描画
    public var color: String?

    public init(name: String, color: String? = nil) {
        self.name = name
        self.color = color
    }
}

public enum MenuAction: Equatable, Sendable {
    case openURL(URL)
    case markRepositoryRead(account: GitHubAccount, repository: String)
    case markThreadRead(account: GitHubAccount, threadURL: URL)
}
