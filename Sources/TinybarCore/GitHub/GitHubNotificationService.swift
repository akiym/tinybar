import Foundation

/// "#RRGGBB"。GitHub の Web(Primer のライトテーマ)と同じ意味で色を使う
enum GitHubColor {
    static let accent = "#0969da"
    static let muted = "#8c959f"
    static let open = "#1a7f37"
    static let closed = "#cf222e"
    static let merged = "#8250df"
}

/// メニューの 1 行になる未読 thread
struct NotificationRow: Equatable, Sendable {
    var repository: String
    var title: String
    /// ブラウザで開く先。どこからも得られなければ nil
    var link: URL?
    var symbol: MenuSymbol
    /// 既読にするときの宛先
    var threadURL: URL
}

/// subject.url や latest_comment_url の先にある issue・pull request・commit・release・コメントのうち、使う項目だけ
struct SubjectResource: Decodable, Sendable {
    var htmlURL: URL?
    var state: String?
    var merged: Bool?
    var user: User?

    struct User: Decodable, Sendable {
        var login: String?
    }

    enum CodingKeys: String, CodingKey {
        case htmlURL = "html_url"
        case state, merged, user
    }
}

public struct GitHubNotificationService: Sendable {
    /// GET /notifications の per_page の上限。ページは辿らないので、これを超える未読は手前を既読にするまで出ない
    static let pageSize = 50
    static let maxTitleLength = 80
    private static let emptyJSON = Data("{}".utf8)

    private let client: any GitHubClient

    public init(client: any GitHubClient) {
        self.client = client
    }

    /// アカウントごとに 1 節を作る。あるアカウントの取得に失敗しても、他のアカウントの節は出す
    public func fetchMenu(accounts: [GitHubAccount]) async -> GitHubMenu {
        var sections: [[MenuEntry]] = []
        var unread = 0
        var failed = false
        for account in accounts {
            do {
                let rows = await rows(for: try await unreadThreads(account), account: account)
                unread += rows.count
                sections.append(GitHubMenu.section(account: account, rows: rows))
            } catch {
                failed = true
                sections.append([GitHubMenu.failure(account: account, error: error)])
            }
        }
        return GitHubMenu(
            notificationCount: unread, hasError: failed,
            entries: Array(sections.joined(separator: [MenuEntry.separator])))
    }

    public func markRepositoryRead(_ account: GitHubAccount, repository: String) async throws {
        let url = account.apiBase.appending(path: "repos/\(repository)/notifications")
        _ = try await client.request("PUT", url: url, token: account.token, body: Self.emptyJSON)
    }

    public func markThreadRead(_ account: GitHubAccount, threadURL: URL) async throws {
        guard account.ownsAPI(threadURL) else {
            throw GitHubError.foreignURL(threadURL.host ?? threadURL.absoluteString)
        }
        _ = try await client.request("PATCH", url: threadURL, token: account.token, body: Self.emptyJSON)
    }

    private func unreadThreads(_ account: GitHubAccount) async throws -> [GitHubNotification] {
        let url = URL(string: "\(account.apiBase.absoluteString)/notifications?per_page=\(Self.pageSize)")!
        return try await get([GitHubNotification].self, url: url, token: account.token)
    }

    private func get<T: Decodable>(_ type: T.Type, url: URL, token: String) async throws -> T {
        guard let data = try await client.request("GET", url: url, token: token, body: nil) else {
            throw GitHubError.decoding("empty body")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw GitHubError.decoding(String(describing: error))
        }
    }
}

extension GitHubNotificationService {
    /// thread ごとの問い合わせは並列に投げ、行は thread の順に返す
    func rows(for threads: [GitHubNotification], account: GitHubAccount) async -> [NotificationRow] {
        await withTaskGroup(of: (Int, NotificationRow).self) { group in
            for (index, thread) in threads.enumerated() {
                group.addTask { (index, await row(for: thread, account: account)) }
            }
            var rows: [Int: NotificationRow] = [:]
            for await (index, row) in group {
                rows[index] = row
            }
            return threads.indices.compactMap { rows[$0] }
        }
    }

    /// thread 自体には Web の URL も状態も入っていないので、subject と最新コメントを引いて補う。
    /// 引けなかった分は欠けたまま行にする(通知そのものは落とさない)
    func row(for thread: GitHubNotification, account: GitHubAccount) async -> NotificationRow {
        let subject = thread.subject
        // コメントの無い thread では latest_comment_url が subject と同じ URL になるので、二重に取りに行かない
        let commentURL = subject.latestCommentURL == subject.url ? nil : subject.latestCommentURL
        async let subjectFetch = resource(at: subject.url, account: account)
        async let commentFetch = resource(at: commentURL, account: account)
        let (detail, comment) = await (subjectFetch, commentFetch)

        var title = Self.clipped(subject.title)
        if subject.type == "PullRequest", let author = detail?.user?.login {
            title += " · @\(author)"
        }
        // 最新コメントの位置まで飛べるならそこへ、無理なら subject、それも無理ならリポジトリを開く
        let link = [comment?.htmlURL, detail?.htmlURL, thread.repository.htmlURL].lazy
            .compactMap(Self.browsable).first
        return NotificationRow(
            repository: thread.repository.fullName,
            title: title,
            link: link,
            symbol: Self.symbol(type: subject.type, detail: detail),
            threadURL: thread.url
        )
    }

    /// 応答に入っていた URL を token 付きで辿るので、アカウントの API の外を指すものは取りに行かない
    private func resource(at url: URL?, account: GitHubAccount) async -> SubjectResource? {
        guard let url, account.ownsAPI(url) else { return nil }
        return try? await get(SubjectResource.self, url: url, token: account.token)
    }

    /// 応答の値をそのまま NSWorkspace に渡すと file: や独自スキームも開けてしまうので、Web の URL だけ通す
    static func browsable(_ url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return url
    }

    static func clipped(_ title: String) -> String {
        guard title.count > maxTitleLength else { return title }
        return String(title.prefix(maxTitleLength - 1)) + "…"
    }

    static func symbol(type: String, detail: SubjectResource?) -> MenuSymbol {
        switch type {
        case "PullRequest":
            if detail?.merged == true { return MenuSymbol(name: "arrow.triangle.merge", color: GitHubColor.merged) }
            if detail?.state == "closed" { return MenuSymbol(name: "arrow.triangle.pull", color: GitHubColor.closed) }
            return MenuSymbol(name: "arrow.triangle.pull", color: GitHubColor.open)
        case "Issue":
            if detail?.state == "closed" { return MenuSymbol(name: "checkmark.circle", color: GitHubColor.merged) }
            return MenuSymbol(name: "circle.dot", color: GitHubColor.open)
        case "Commit": return MenuSymbol(name: "circle.circle")
        case "Release": return MenuSymbol(name: "tag")
        case "RepositoryInvitation": return MenuSymbol(name: "person.badge.plus")
        default: return MenuSymbol(name: "bell")
        }
    }
}
