import Foundation

public struct GitHubAccount: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case github
        case enterprise

        /// Keychain に保存する secret 名
        public var secretName: String {
            switch self {
            case .github: "github_token"
            case .enterprise: "github_enterprise_token"
            }
        }

        public var label: String {
            switch self {
            case .github: "GitHub"
            case .enterprise: "GitHub Enterprise"
            }
        }
    }

    public var kind: Kind
    public var apiBase: URL
    public var webBase: URL
    public var token: String

    public init(kind: Kind, apiBase: URL, webBase: URL, token: String) {
        self.kind = kind
        self.apiBase = apiBase
        self.webBase = webBase
        self.token = token
    }

    public static func github(token: String) -> GitHubAccount {
        GitHubAccount(
            kind: .github,
            apiBase: URL(string: "https://api.github.com")!,
            webBase: URL(string: "https://github.com")!,
            token: token
        )
    }

    public static func enterprise(apiBase: URL, token: String) -> GitHubAccount {
        GitHubAccount(kind: .enterprise, apiBase: apiBase, webBase: webBase(fromAPI: apiBase), token: token)
    }

    public struct Resolution: Equatable, Sendable {
        public var accounts: [GitHubAccount]
        /// 設定の不足で GHE を使わなかった理由。ログに留める
        public var warning: String?
        /// 宛先が合わず token を送らなかった理由。利用者に知らせる
        public var refusal: String?

        init(accounts: [GitHubAccount], warning: String? = nil, refusal: String? = nil) {
            self.accounts = accounts
            self.warning = warning
            self.refusal = refusal
        }
    }

    /// GHE は Keychain の値と API の両方が揃い、値が今の API の宛先に縛られているときだけ使う。
    /// 片方しか無ければ GHE だけを無視して warning で、宛先が合わなければ token を送らず refusal でその旨を返す
    public static func accounts(githubToken: String?, enterpriseSecret: String?, enterpriseAPI: String?) -> Resolution {
        var accounts: [GitHubAccount] = []
        if let githubToken {
            accounts.append(.github(token: githubToken))
        }
        let name = Kind.enterprise.secretName
        switch (enterpriseSecret, enterpriseAPI.flatMap { URL(string: $0) }) {
        case (let secret?, let api?):
            let again = "run `tinybar secret set \(name)` again"
            guard let credential = EnterpriseCredential(stored: secret) else {
                return Resolution(
                    accounts: accounts,
                    refusal: "\(name) in Keychain is not bound to an API host, so it is not used; \(again).")
            }
            let origin = EnterpriseCredential.origin(ofAPI: api.absoluteString)
            guard credential.origin == origin else {
                return Resolution(
                    accounts: accounts,
                    refusal:
                        "\(name) was saved for \(credential.origin), but github.enterprise_api points to \(origin ?? api.absoluteString). The token was not sent. If you changed the host yourself, \(again)."
                )
            }
            accounts.append(.enterprise(apiBase: api, token: credential.token))
            return Resolution(accounts: accounts)
        case (.some, nil):
            return Resolution(
                accounts: accounts, warning: "\(name) is in Keychain but github.enterprise_api is not set; ignoring")
        case (nil, .some):
            return Resolution(
                accounts: accounts, warning: "github.enterprise_api is set but \(name) is not in Keychain; ignoring")
        case (nil, nil):
            return Resolution(accounts: accounts)
        }
    }

    /// token を付けて送ってよい宛先か。API の応答に入っている URL をそのまま辿るので、https で API と同じホストのものに限る
    public func ownsAPI(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == apiBase.host?.lowercased() && url.port == apiBase.port
    }

    /// GHE の API ベース URL (https://ghe.example.test/api/v3) から Web のベース URL を導く
    static func webBase(fromAPI api: URL) -> URL {
        var text = api.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix("/api/v3") { text.removeLast("/api/v3".count) }
        return URL(string: text) ?? api
    }
}

/// Keychain に置く GHE の token。保存した時点の API の宛先(origin)と 1 つの値にまとめる。
/// 設定ファイルは Keychain を読めないプロセスにも書けるので、enterprise_api を書き換えるだけで token を別のホストへ
/// 送らせられないよう、宛先を token と同じ値に入れる。別の項目や属性に分けると、token を読めなくても宛先だけ差し替えられる
public struct EnterpriseCredential: Codable, Equatable, Sendable {
    /// "host" か "host:port"。小文字
    public var origin: String
    public var token: String

    /// api が https の URL でなければ nil
    public init?(api: String, token: String) {
        guard let origin = Self.origin(ofAPI: api) else { return nil }
        self.origin = origin
        self.token = token
    }

    /// Keychain の値から戻す。宛先を持たない値(以前の版が保存した token そのもの)は nil
    public init?(stored: String) {
        guard let decoded = try? JSONDecoder().decode(Self.self, from: Data(stored.utf8)) else { return nil }
        self = decoded
    }

    /// Keychain に置く値
    public var stored: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // 文字列 2 つの struct の encode は失敗しない
        return String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
    }

    public static func origin(ofAPI api: String) -> String? {
        guard let url = URL(string: api), url.scheme?.lowercased() == "https",
            let host = url.host?.lowercased(), !host.isEmpty
        else { return nil }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}
