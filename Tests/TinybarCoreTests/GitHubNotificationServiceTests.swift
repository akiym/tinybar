import Foundation
import Testing

@testable import TinybarCore

/// URL とメソッドごとに固定レスポンスを返し、受けたリクエストを記録する
final class FakeGitHubClient: GitHubClient, @unchecked Sendable {
    struct Request: Equatable {
        var method: String
        var url: String
        var body: String?
    }

    private let lock = NSLock()
    private var responses: [String: Result<Data?, GitHubError>] = [:]
    private var recorded: [Request] = []

    var requests: [Request] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func stub(_ method: String = "GET", _ url: String, json: String) {
        set(method, url, .success(Data(json.utf8)))
    }

    func stub(_ method: String = "GET", _ url: String, empty: Void) {
        set(method, url, .success(nil))
    }

    func stub(_ method: String = "GET", _ url: String, error: GitHubError) {
        set(method, url, .failure(error))
    }

    func stub(_ url: String, json: String) { stub("GET", url, json: json) }
    func stub(_ url: String, empty: Void) { stub("GET", url, empty: empty) }
    func stub(_ url: String, error: GitHubError) { stub("GET", url, error: error) }

    private func set(_ method: String, _ url: String, _ response: Result<Data?, GitHubError>) {
        lock.lock()
        defer { lock.unlock() }
        responses["\(method) \(url)"] = response
    }

    private func record(_ method: String, _ url: URL, _ body: Data?) -> Result<Data?, GitHubError>? {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(
            Request(method: method, url: url.absoluteString, body: body.map { String(decoding: $0, as: UTF8.self) }))
        return responses["\(method) \(url.absoluteString)"]
    }

    func request(_ method: String, url: URL, token: String, body: Data?) async throws -> Data? {
        let response = record(method, url, body)
        guard let response else { throw GitHubError.http(404) }
        return try response.get()
    }
}

@Suite struct GitHubNotificationServiceTests {
    let github = GitHubAccount.github(token: "gh")
    let enterprise = GitHubAccount.enterprise(apiBase: URL(string: "https://ghe.example.test/api/v3")!, token: "ghe")

    // MARK: clipped

    @Test func keepsTitleAtTheLimit() {
        let title = String(repeating: "a", count: 80)
        #expect(GitHubNotificationService.clipped(title) == title)
    }

    @Test func clipsTitleOverTheLimit() {
        let title = String(repeating: "a", count: 81)
        #expect(GitHubNotificationService.clipped(title) == String(repeating: "a", count: 79) + "…")
    }

    @Test func decodesNotificationJSON() throws {
        let json = """
            [{"id":"1","url":"https://api.github.com/notifications/threads/1",
              "subject":{"title":"Fix","type":"PullRequest","url":"https://api.github.com/repos/o/r/pulls/12","latest_comment_url":"https://api.github.com/repos/o/r/issues/comments/9"},
              "repository":{"full_name":"o/r","html_url":"https://github.com/o/r"}},
             {"id":"2","url":"https://api.github.com/notifications/threads/2",
              "subject":{"title":"Chat","type":"Discussion","url":null,"latest_comment_url":null},
              "repository":{"full_name":"o/r","html_url":"https://github.com/o/r"}}]
            """
        let notifications = try JSONDecoder().decode([GitHubNotification].self, from: Data(json.utf8))
        #expect(notifications.count == 2)
        #expect(
            notifications[0].subject.latestCommentURL?.absoluteString
                == "https://api.github.com/repos/o/r/issues/comments/9")
        #expect(notifications[0].repository.fullName == "o/r")
        #expect(notifications[1].subject.url == nil)
        #expect(notifications[1].subject.latestCommentURL == nil)
    }

    // MARK: row

    private func notification(
        id: String = "1",
        title: String = "Fix bug",
        type: String = "PullRequest",
        subjectURL: String? = "https://api.github.com/repos/o/r/pulls/12",
        commentURL: String? = nil,
        repository: String = "o/r",
        repositoryURL: String? = "https://github.com/o/r"
    ) -> GitHubNotification {
        GitHubNotification(
            id: id,
            url: URL(string: "https://api.github.com/notifications/threads/\(id)")!,
            subject: .init(
                title: title, type: type, url: subjectURL.flatMap(URL.init(string:)),
                latestCommentURL: commentURL.flatMap(URL.init(string:))),
            repository: .init(fullName: repository, htmlURL: repositoryURL.flatMap(URL.init(string:)))
        )
    }

    @Test func openPullRequestGetsAuthorAndGreenSymbol() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/pulls/12",
            json:
                #"{"html_url":"https://github.com/o/r/pull/12","state":"open","merged":false,"user":{"login":"alice"}}"#
        )
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(for: notification(), account: github)
        #expect(formatted.title == "Fix bug · @alice")
        #expect(formatted.symbol == MenuSymbol(name: "arrow.triangle.pull", color: "#1a7f37"))
        #expect(formatted.link?.absoluteString == "https://github.com/o/r/pull/12")
        #expect(formatted.threadURL.absoluteString == "https://api.github.com/notifications/threads/1")
        #expect(formatted.repository == "o/r")
        #expect(client.requests == [.init(method: "GET", url: "https://api.github.com/repos/o/r/pulls/12", body: nil)])
    }

    @Test func mergedAndClosedPullRequestSymbols() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/pulls/1", json: #"{"state":"closed","merged":true,"user":{"login":"a"}}"#)
        client.stub(
            "https://api.github.com/repos/o/r/pulls/2", json: #"{"state":"closed","merged":false,"user":{"login":"a"}}"#
        )
        let service = GitHubNotificationService(client: client)
        let merged = await service.row(
            for:
                notification(id: "1", subjectURL: "https://api.github.com/repos/o/r/pulls/1"), account: github)
        let closed = await service.row(
            for:
                notification(id: "2", subjectURL: "https://api.github.com/repos/o/r/pulls/2"), account: github)
        #expect(merged.symbol == MenuSymbol(name: "arrow.triangle.merge", color: "#8250df"))
        #expect(closed.symbol == MenuSymbol(name: "arrow.triangle.pull", color: "#cf222e"))
    }

    @Test func issueSymbolsAndNoAuthorSuffix() async {
        let client = FakeGitHubClient()
        client.stub("https://api.github.com/repos/o/r/issues/1", json: #"{"state":"open","user":{"login":"a"}}"#)
        client.stub("https://api.github.com/repos/o/r/issues/2", json: #"{"state":"closed","user":{"login":"a"}}"#)
        let service = GitHubNotificationService(client: client)
        let open = await service.row(
            for:
                notification(id: "1", type: "Issue", subjectURL: "https://api.github.com/repos/o/r/issues/1"),
            account: github)
        let closed = await service.row(
            for:
                notification(id: "2", type: "Issue", subjectURL: "https://api.github.com/repos/o/r/issues/2"),
            account: github)
        #expect(open.title == "Fix bug")
        #expect(open.symbol == MenuSymbol(name: "circle.dot", color: "#1a7f37"))
        #expect(closed.symbol == MenuSymbol(name: "checkmark.circle", color: "#8250df"))
    }

    @Test func otherTypesUseTemplateSymbols() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/commits/abc", json: #"{"html_url":"https://github.com/o/r/commit/abc"}"#)
        let service = GitHubNotificationService(client: client)
        let commit = await service.row(
            for: notification(type: "Commit", subjectURL: "https://api.github.com/repos/o/r/commits/abc"),
            account: github)
        let release = await service.row(
            for: notification(type: "Release", subjectURL: "https://api.github.com/repos/o/r/releases/5"),
            account: github)
        let invitation = await service.row(
            for: notification(type: "RepositoryInvitation", subjectURL: nil), account: github)
        let unknown = await service.row(for: notification(type: "Discussion", subjectURL: nil), account: github)
        #expect(commit.symbol == MenuSymbol(name: "circle.circle"))
        #expect(commit.link?.absoluteString == "https://github.com/o/r/commit/abc")
        #expect(release.symbol == MenuSymbol(name: "tag"))
        #expect(invitation.symbol == MenuSymbol(name: "person.badge.plus"))
        #expect(unknown.symbol == MenuSymbol(name: "bell"))
    }

    @Test func doesNotFetchTheSubjectTwiceWhenItIsAlsoTheLatestComment() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/pulls/12",
            json: #"{"html_url":"https://github.com/o/r/pull/12","state":"open"}"#)
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(
            for: notification(commentURL: "https://api.github.com/repos/o/r/pulls/12"), account: github)
        #expect(formatted.link?.absoluteString == "https://github.com/o/r/pull/12")
        #expect(client.requests == [.init(method: "GET", url: "https://api.github.com/repos/o/r/pulls/12", body: nil)])
    }

    @Test func prefersLatestCommentHTMLURL() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/pulls/12", json: #"{"state":"open","merged":false,"user":{"login":"a"}}"#)
        client.stub(
            "https://api.github.com/repos/o/r/issues/comments/9",
            json: #"{"html_url":"https://github.com/o/r/pull/12#issuecomment-9"}"#)
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(
            for:
                notification(commentURL: "https://api.github.com/repos/o/r/issues/comments/9"), account: github)
        #expect(formatted.link?.absoluteString == "https://github.com/o/r/pull/12#issuecomment-9")
    }

    // API の応答に入っている URL へ token を付けて取りに行くので、アカウントの API と違う宛先には送らない
    @Test func doesNotSendTokenOutsideAccountAPI() async {
        let client = FakeGitHubClient()
        let service = GitHubNotificationService(client: client)
        _ = await service.row(
            for:
                notification(
                    subjectURL: "https://evil.example.test/repos/o/r/pulls/12",
                    commentURL: "https://evil.example.test/repos/o/r/issues/comments/9"),
            account: github)
        _ = await service.row(
            for:
                notification(
                    subjectURL: "http://api.github.com/repos/o/r/pulls/12",
                    commentURL: "http://api.github.com/repos/o/r/issues/comments/9"),
            account: github)
        _ = await service.row(
            for:
                notification(subjectURL: "https://api.github.com.evil.example.test/repos/o/r/pulls/12"), account: github
        )
        #expect(client.requests.isEmpty)
    }

    @Test func linkIgnoresNonWebURLFromComment() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/issues/comments/9",
            json: #"{"html_url":"file:///Applications/Calculator.app"}"#)
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(
            for:
                notification(
                    type: "Commit", subjectURL: nil, commentURL: "https://api.github.com/repos/o/r/issues/comments/9"),
            account: github)
        #expect(formatted.link?.absoluteString == "https://github.com/o/r")
    }

    @Test func linkIsNilWhenNoWebURLIsAvailable() async {
        let service = GitHubNotificationService(client: FakeGitHubClient())
        let formatted = await service.row(
            for:
                notification(type: "Discussion", subjectURL: nil, repositoryURL: "file:///etc/passwd"), account: github)
        #expect(formatted.link == nil)
    }

    @Test func fallsBackToSubjectHTMLURLWhenCommentHasNone() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/pulls/12",
            json: #"{"html_url":"https://github.com/o/r/pull/12","state":"open","merged":false}"#)
        client.stub("https://api.github.com/repos/o/r/issues/comments/9", json: #"{"id":9}"#)
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(
            for:
                notification(commentURL: "https://api.github.com/repos/o/r/issues/comments/9"), account: github)
        #expect(formatted.link?.absoluteString == "https://github.com/o/r/pull/12")
    }

    @Test func fallsBackToRepositoryURLWhenSubjectHasNoURL() async {
        let service = GitHubNotificationService(client: FakeGitHubClient())
        let withRepo = await service.row(for: notification(type: "Discussion", subjectURL: nil), account: github)
        let without = await service.row(
            for:
                notification(type: "Discussion", subjectURL: nil, repositoryURL: nil), account: github)
        #expect(withRepo.link?.absoluteString == "https://github.com/o/r")
        #expect(without.link == nil)
    }

    @Test func detailFetchFailureKeepsNotification() async {
        let client = FakeGitHubClient()
        client.stub("https://api.github.com/repos/o/r/pulls/12", error: .http(500))
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(for: notification(), account: github)
        #expect(formatted.title == "Fix bug")
        #expect(formatted.symbol == MenuSymbol(name: "arrow.triangle.pull", color: "#1a7f37"))
        #expect(formatted.link?.absoluteString == "https://github.com/o/r")
    }

    @Test func emptyDetailBodyIsIgnored() async {
        let client = FakeGitHubClient()
        client.stub("https://api.github.com/repos/o/r/pulls/12", empty: ())
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(for: notification(), account: github)
        #expect(formatted.title == "Fix bug")
        #expect(formatted.symbol == MenuSymbol(name: "arrow.triangle.pull", color: "#1a7f37"))
    }

    @Test func truncatesBeforeAppendingAuthor() async {
        let client = FakeGitHubClient()
        client.stub(
            "https://api.github.com/repos/o/r/pulls/12",
            json: #"{"state":"open","merged":false,"user":{"login":"alice"}}"#)
        let service = GitHubNotificationService(client: client)
        let formatted = await service.row(for: notification(title: String(repeating: "x", count: 100)), account: github)
        #expect(formatted.title == String(repeating: "x", count: 79) + "… · @alice")
    }

    @Test func rowsKeepThreadOrder() async {
        let client = FakeGitHubClient()
        for i in 1...5 {
            client.stub(
                "https://api.github.com/repos/o/r/pulls/\(i)",
                json: #"{"state":"open","merged":false,"user":{"login":"u\#(i)"}}"#)
        }
        let service = GitHubNotificationService(client: client)
        let notifications = (1...5).map {
            notification(id: "\($0)", title: "t\($0)", subjectURL: "https://api.github.com/repos/o/r/pulls/\($0)")
        }
        let formatted = await service.rows(for: notifications, account: github)
        #expect(formatted.map(\.title) == ["t1 · @u1", "t2 · @u2", "t3 · @u3", "t4 · @u4", "t5 · @u5"])
    }

    // MARK: fetchMenu

    private func stubNotifications(_ client: FakeGitHubClient, account: GitHubAccount, _ json: String) {
        client.stub("\(account.apiBase.absoluteString)/notifications?per_page=50", json: json)
    }

    private let twoRepos = """
        [{"id":"1","url":"https://api.github.com/notifications/threads/1",
          "subject":{"title":"Zeta","type":"Commit","url":"https://api.github.com/repos/o/zeta/commits/a","latest_comment_url":null},
          "repository":{"full_name":"o/zeta","html_url":"https://github.com/o/zeta"}},
         {"id":"2","url":"https://api.github.com/notifications/threads/2",
          "subject":{"title":"Alpha one","type":"Commit","url":"https://api.github.com/repos/o/alpha/commits/b","latest_comment_url":null},
          "repository":{"full_name":"o/alpha","html_url":"https://github.com/o/alpha"}},
         {"id":"3","url":"https://api.github.com/notifications/threads/3",
          "subject":{"title":"Alpha two","type":"Commit","url":"https://api.github.com/repos/o/alpha/commits/c","latest_comment_url":null},
          "repository":{"full_name":"o/alpha","html_url":"https://github.com/o/alpha"}}]
        """

    @Test func buildsGroupedMenuForGitHubOnly() async {
        let client = FakeGitHubClient()
        stubNotifications(client, account: github, twoRepos)
        for (repository, sha) in [("zeta", "a"), ("alpha", "b"), ("alpha", "c")] {
            client.stub(
                "https://api.github.com/repos/o/\(repository)/commits/\(sha)",
                json: #"{"html_url":"https://github.com/o/\#(repository)/commit/\#(sha)"}"#)
        }
        let service = GitHubNotificationService(client: client)
        let menu = await service.fetchMenu(accounts: [github])

        #expect(menu.notificationCount == 3)
        #expect(menu.hasError == false)
        let commit = MenuSymbol(name: "circle.circle")
        func thread(_ id: Int) -> URL { URL(string: "https://api.github.com/notifications/threads/\(id)")! }
        // リポジトリは API の順で最初に現れた順(zeta → alpha)、その中も API の順
        let expected: [MenuEntry] = [
            .item(
                MenuItem(
                    title: "GitHub: 3 unread", color: "#0969da",
                    action: .openURL(URL(string: "https://github.com/notifications")!))),
            .item(
                MenuItem(
                    title: "o/zeta",
                    alternate: MenuItem.Alternate(
                        title: "Mark all 1 in o/zeta as read",
                        action: .markRepositoryRead(account: github, repository: "o/zeta")))),
            .item(
                MenuItem(
                    title: "Zeta", symbol: commit, action: .openURL(URL(string: "https://github.com/o/zeta/commit/a")!),
                    alternate: MenuItem.Alternate(
                        title: "Mark as read: Zeta", symbol: commit,
                        action: .markThreadRead(account: github, threadURL: thread(1)))
                )),
            .item(
                MenuItem(
                    title: "o/alpha",
                    alternate: MenuItem.Alternate(
                        title: "Mark all 2 in o/alpha as read",
                        action: .markRepositoryRead(account: github, repository: "o/alpha")))),
            .item(
                MenuItem(
                    title: "Alpha one", symbol: commit,
                    action: .openURL(URL(string: "https://github.com/o/alpha/commit/b")!),
                    alternate: MenuItem.Alternate(
                        title: "Mark as read: Alpha one", symbol: commit,
                        action: .markThreadRead(account: github, threadURL: thread(2)))
                )),
            .item(
                MenuItem(
                    title: "Alpha two", symbol: commit,
                    action: .openURL(URL(string: "https://github.com/o/alpha/commit/c")!),
                    alternate: MenuItem.Alternate(
                        title: "Mark as read: Alpha two", symbol: commit,
                        action: .markThreadRead(account: github, threadURL: thread(3)))
                )),
        ]
        #expect(menu.entries == expected)
    }

    @Test func interleavedRepositoriesAreGroupedAtFirstAppearance() {
        func row(_ repository: String, _ title: String) -> NotificationRow {
            NotificationRow(
                repository: repository, title: title, link: nil, symbol: MenuSymbol(name: "bell"),
                threadURL: URL(string: "https://api.github.com/notifications/threads/\(title)")!)
        }
        let entries = GitHubMenu.section(
            account: github, rows: [row("o/b", "1"), row("o/a", "2"), row("o/b", "3")])
        let titles = entries.compactMap { entry -> String? in
            guard case .item(let item) = entry else { return nil }
            return item.title
        }
        #expect(titles == ["GitHub: 3 unread", "o/b", "1", "3", "o/a", "2"])
    }

    @Test func noNotificationsShowsPlaceholderRow() async {
        let client = FakeGitHubClient()
        stubNotifications(client, account: github, "[]")
        let menu = await GitHubNotificationService(client: client).fetchMenu(accounts: [github])
        #expect(menu.notificationCount == 0)
        #expect(menu.hasError == false)
        #expect(
            menu.entries == [
                .item(
                    MenuItem(
                        title: "GitHub: no unread notifications", color: "#8c959f",
                        action: .openURL(URL(string: "https://github.com/notifications")!)))
            ])
    }

    @Test func bothAccountsAreSeparatedAndEnterpriseLinksToWebBase() async {
        let client = FakeGitHubClient()
        stubNotifications(client, account: github, "[]")
        stubNotifications(
            client, account: enterprise,
            """
            [{"id":"9","url":"https://ghe.example.test/api/v3/notifications/threads/9",
              "subject":{"title":"GHE issue","type":"Issue","url":"https://ghe.example.test/api/v3/repos/o/r/issues/3","latest_comment_url":null},
              "repository":{"full_name":"o/r","html_url":"https://ghe.example.test/o/r"}}]
            """)
        client.stub(
            "https://ghe.example.test/api/v3/repos/o/r/issues/3",
            json: #"{"html_url":"https://ghe.example.test/o/r/issues/3","state":"open"}"#)
        let menu = await GitHubNotificationService(client: client).fetchMenu(accounts: [github, enterprise])

        #expect(menu.notificationCount == 1)
        #expect(
            menu.entries[0]
                == .item(
                    MenuItem(
                        title: "GitHub: no unread notifications", color: "#8c959f",
                        action: .openURL(URL(string: "https://github.com/notifications")!))))
        #expect(menu.entries[1] == .separator)
        #expect(
            menu.entries[2]
                == .item(
                    MenuItem(
                        title: "GitHub Enterprise: 1 unread", color: "#0969da",
                        action: .openURL(URL(string: "https://ghe.example.test/notifications")!))))
        guard case .item(let issue) = menu.entries[4] else {
            Issue.record("missing issue row")
            return
        }
        #expect(issue.title == "GHE issue")
        #expect(issue.action == .openURL(URL(string: "https://ghe.example.test/o/r/issues/3")!))
        #expect(
            issue.alternate?.action
                == .markThreadRead(
                    account: enterprise,
                    threadURL: URL(string: "https://ghe.example.test/api/v3/notifications/threads/9")!))
        #expect(menu.entries.count == 5)
    }

    @Test func enterpriseOnlyHasNoSeparator() async {
        let client = FakeGitHubClient()
        stubNotifications(client, account: enterprise, "[]")
        let menu = await GitHubNotificationService(client: client).fetchMenu(accounts: [enterprise])
        #expect(
            menu.entries == [
                .item(
                    MenuItem(
                        title: "GitHub Enterprise: no unread notifications", color: "#8c959f",
                        action: .openURL(URL(string: "https://ghe.example.test/notifications")!)))
            ])
    }

    @Test func unauthorizedAccountBecomesErrorRow() async {
        let client = FakeGitHubClient()
        client.stub("https://api.github.com/notifications?per_page=50", error: .http(401))
        stubNotifications(client, account: enterprise, "[]")
        let menu = await GitHubNotificationService(client: client).fetchMenu(accounts: [github, enterprise])
        #expect(menu.hasError == true)
        #expect(menu.notificationCount == 0)
        #expect(menu.entries[0] == .item(MenuItem(title: "GitHub: failed to fetch (HTTP 401)", color: "#8c959f")))
        #expect(menu.entries[1] == .separator)
        #expect(
            menu.entries[2]
                == .item(
                    MenuItem(
                        title: "GitHub Enterprise: no unread notifications", color: "#8c959f",
                        action: .openURL(URL(string: "https://ghe.example.test/notifications")!))))
    }

    @Test func malformedNotificationsBecomesErrorRow() async {
        let client = FakeGitHubClient()
        stubNotifications(client, account: github, #"{"message":"oops"}"#)
        let menu = await GitHubNotificationService(client: client).fetchMenu(accounts: [github])
        #expect(menu.hasError == true)
        guard case .item(let row) = menu.entries[0] else {
            Issue.record("missing row")
            return
        }
        #expect(row.title.hasPrefix("GitHub: failed to fetch (invalid response:"))
        #expect(row.color == "#8c959f")
        #expect(row.action == nil)
    }

    @Test func emptyNotificationsBodyBecomesErrorRow() async {
        let client = FakeGitHubClient()
        client.stub("https://api.github.com/notifications?per_page=50", empty: ())
        let menu = await GitHubNotificationService(client: client).fetchMenu(accounts: [github])
        #expect(menu.hasError == true)
        #expect(
            menu.entries[0]
                == .item(MenuItem(title: "GitHub: failed to fetch (invalid response: empty body)", color: "#8c959f")))
    }

    // MARK: mark as read

    @Test func markRepositoryReadSendsPut() async throws {
        let client = FakeGitHubClient()
        client.stub("PUT", "https://api.github.com/repos/o/r/notifications", empty: ())
        try await GitHubNotificationService(client: client).markRepositoryRead(github, repository: "o/r")
        #expect(
            client.requests == [.init(method: "PUT", url: "https://api.github.com/repos/o/r/notifications", body: "{}")]
        )
    }

    @Test func markThreadReadSendsPatch() async throws {
        let client = FakeGitHubClient()
        let thread = URL(string: "https://ghe.example.test/api/v3/notifications/threads/9")!
        client.stub("PATCH", thread.absoluteString, empty: ())
        try await GitHubNotificationService(client: client).markThreadRead(enterprise, threadURL: thread)
        #expect(client.requests == [.init(method: "PATCH", url: thread.absoluteString, body: "{}")])
    }

    @Test func markThreadReadRefusesURLOutsideAccountAPI() async {
        let client = FakeGitHubClient()
        let thread = URL(string: "https://evil.example.test/notifications/threads/9")!
        client.stub("PATCH", thread.absoluteString, empty: ())
        await #expect(throws: GitHubError.foreignURL("evil.example.test")) {
            try await GitHubNotificationService(client: client).markThreadRead(github, threadURL: thread)
        }
        #expect(client.requests.isEmpty)
    }

    @Test func markReadPropagatesErrors() async {
        let client = FakeGitHubClient()
        client.stub("PUT", "https://api.github.com/repos/o/r/notifications", error: .http(403))
        await #expect(throws: GitHubError.http(403)) {
            try await GitHubNotificationService(client: client).markRepositoryRead(github, repository: "o/r")
        }
    }
}
