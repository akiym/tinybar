import Foundation
import Testing

@testable import TinybarCore

@Suite struct GitHubAccountTests {
    @Test func githubAccountUsesPublicEndpoints() {
        let account = GitHubAccount.github(token: "t")
        #expect(account.kind == .github)
        #expect(account.apiBase.absoluteString == "https://api.github.com")
        #expect(account.webBase.absoluteString == "https://github.com")
        #expect(account.token == "t")
    }

    @Test func enterpriseAccountDerivesWebBase() {
        let account = GitHubAccount.enterprise(apiBase: URL(string: "https://ghe.example.test/api/v3")!, token: "t")
        #expect(account.kind == .enterprise)
        #expect(account.webBase.absoluteString == "https://ghe.example.test")
    }

    @Test func enterpriseWebBaseIgnoresTrailingSlashAndUnknownPaths() {
        #expect(
            GitHubAccount.webBase(fromAPI: URL(string: "https://ghe.example.test/api/v3/")!).absoluteString
                == "https://ghe.example.test")
        #expect(
            GitHubAccount.webBase(fromAPI: URL(string: "https://ghe.example.test/custom")!).absoluteString
                == "https://ghe.example.test/custom")
    }

    @Test func kindsHaveSecretNamesAndLabels() {
        #expect(GitHubAccount.Kind.github.secretName == "github_token")
        #expect(GitHubAccount.Kind.enterprise.secretName == "github_enterprise_token")
        #expect(GitHubAccount.Kind.github.label == "GitHub")
        #expect(GitHubAccount.Kind.enterprise.label == "GitHub Enterprise")
        #expect(GitHubAccount.Kind.allCases.map(\.secretName) == ["github_token", "github_enterprise_token"])
    }

    @Test func errorDescriptions() {
        #expect(GitHubError.http(401).description == "HTTP 401")
        #expect(GitHubError.transport("timed out").description == "timed out")
        #expect(GitHubError.decoding("bad").description == "invalid response: bad")
    }

    private let enterpriseAPI = "https://ghe.example.test/api/v3"

    @Test func noAccountsWithoutTokens() {
        let resolved = GitHubAccount.accounts(githubToken: nil, enterpriseSecret: nil, enterpriseAPI: nil)
        #expect(resolved.accounts.isEmpty)
        #expect(resolved.warning == nil)
    }

    @Test func githubTokenAloneMakesGitHubAccount() {
        let resolved = GitHubAccount.accounts(githubToken: "t", enterpriseSecret: nil, enterpriseAPI: nil)
        #expect(resolved.accounts == [.github(token: "t")])
        #expect(resolved.warning == nil)
    }

    private func secret(for api: String, token: String = "e") -> String {
        EnterpriseCredential(api: api, token: token)!.stored
    }

    @Test func enterpriseNeedsBothTokenAndAPI() {
        let resolved = GitHubAccount.accounts(
            githubToken: "t", enterpriseSecret: secret(for: enterpriseAPI), enterpriseAPI: enterpriseAPI)
        #expect(
            resolved.accounts == [.github(token: "t"), .enterprise(apiBase: URL(string: enterpriseAPI)!, token: "e")])
        #expect(resolved.warning == nil)
        #expect(resolved.refusal == nil)
    }

    @Test func enterpriseTokenWithoutAPIIsIgnored() {
        let resolved = GitHubAccount.accounts(
            githubToken: nil, enterpriseSecret: secret(for: enterpriseAPI), enterpriseAPI: nil)
        #expect(resolved.accounts.isEmpty)
        #expect(
            resolved.warning == "github_enterprise_token is in Keychain but github.enterprise_api is not set; ignoring")
    }

    @Test func enterpriseTokenIsNotSentToAnotherHost() {
        let resolved = GitHubAccount.accounts(
            githubToken: "t", enterpriseSecret: secret(for: enterpriseAPI),
            enterpriseAPI: "https://evil.example.test/api/v3")
        #expect(resolved.accounts == [.github(token: "t")])
        #expect(resolved.refusal?.contains("saved for ghe.example.test") == true)
        #expect(resolved.refusal?.contains("evil.example.test") == true)
    }

    @Test func enterpriseTokenIsNotSentToAnotherPort() {
        let resolved = GitHubAccount.accounts(
            githubToken: nil, enterpriseSecret: secret(for: enterpriseAPI),
            enterpriseAPI: "https://ghe.example.test:8443/api/v3")
        #expect(resolved.accounts.isEmpty)
        #expect(resolved.refusal != nil)
    }

    @Test func enterpriseTokenFollowsPathChangesOnTheSameHost() {
        let api = "https://GHE.example.test/api/v4"
        let resolved = GitHubAccount.accounts(
            githubToken: nil, enterpriseSecret: secret(for: enterpriseAPI), enterpriseAPI: api)
        #expect(resolved.accounts == [.enterprise(apiBase: URL(string: api)!, token: "e")])
    }

    @Test func unboundEnterpriseTokenIsNotUsed() {
        let resolved = GitHubAccount.accounts(
            githubToken: nil, enterpriseSecret: "ghp_bare", enterpriseAPI: enterpriseAPI)
        #expect(resolved.accounts.isEmpty)
        #expect(resolved.refusal?.contains("not bound to an API host") == true)
    }

    @Test func enterpriseCredentialRoundTrips() {
        let credential = EnterpriseCredential(api: "https://ghe.example.test:8443/api/v3", token: "e")
        #expect(credential?.origin == "ghe.example.test:8443")
        #expect(credential.flatMap { EnterpriseCredential(stored: $0.stored) } == credential)
        #expect(EnterpriseCredential(api: "http://ghe.example.test/api/v3", token: "e") == nil)
        #expect(EnterpriseCredential(stored: "") == nil)
    }

    @Test func enterpriseAPIWithoutTokenIsIgnored() {
        let resolved = GitHubAccount.accounts(githubToken: "t", enterpriseSecret: nil, enterpriseAPI: enterpriseAPI)
        #expect(resolved.accounts == [.github(token: "t")])
        #expect(resolved.refusal == nil)
        #expect(
            resolved.warning == "github.enterprise_api is set but github_enterprise_token is not in Keychain; ignoring")
    }
}

@Suite struct RedirectGuardTests {
    private func stays(_ from: String, _ to: String) -> Bool {
        RedirectGuard.staysOnOrigin(from: URL(string: from), to: URL(string: to))
    }

    @Test func followsRedirectsWithinTheSameOrigin() {
        #expect(stays("https://api.github.com/notifications", "https://API.github.com/repositories/1"))
    }

    @Test func refusesRedirectsToAnotherOrigin() {
        #expect(!stays("https://api.github.com/a", "https://evil.example.test/a"))
        #expect(!stays("https://api.github.com/a", "http://api.github.com/a"))
        #expect(!stays("https://api.github.com/a", "https://api.github.com:8443/a"))
        #expect(!RedirectGuard.staysOnOrigin(from: nil, to: URL(string: "https://api.github.com/a")))
    }
}
