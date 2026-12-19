import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum GitHubError: Error, Equatable, Sendable, CustomStringConvertible {
    case http(Int)
    case transport(String)
    case decoding(String)
    /// API の応答に入っていた URL がアカウントの API の外を指していた。値はそのホスト
    case foreignURL(String)

    public var description: String {
        switch self {
        case .http(let status): "HTTP \(status)"
        case .transport(let message): message
        case .decoding(let message): "invalid response: \(message)"
        case .foreignURL(let host): "refusing to send the token to \(host)"
        }
    }
}

public protocol GitHubClient: Sendable {
    /// 2xx 以外は GitHubError.http を投げる。本文が空なら nil
    func request(_ method: String, url: URL, token: String, body: Data?) async throws -> Data?
}

public struct URLSessionGitHubClient: GitHubClient {
    // 既読化直後の再取得が古いキャッシュを返さないため、また token を含むリクエストをディスクに残さないため
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }

    public func request(_ method: String, url: URL, token: String, body: Data?) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("tinybar", forHTTPHeaderField: "User-Agent")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw GitHubError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.transport("not an HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw GitHubError.http(http.statusCode)
        }
        return data.isEmpty ? nil : data
    }
}

/// 別のオリジンへのリダイレクトは辿らず、3xx をそのまま応答にする(呼び出し側では GitHubError.http になる)。
/// 送り先は ownsAPI で確かめてあるが、URLSession が辿った先はその検査を通らない。token を付けた要求が
/// API の外へ出ないことを、リダイレクト時にヘッダーが落ちるかどうかという実装の挙動に頼らずに保証する
final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    static func staysOnOrigin(from original: URL?, to destination: URL?) -> Bool {
        guard let original, let destination,
            let scheme = original.scheme?.lowercased(), let host = original.host?.lowercased()
        else { return false }
        return destination.scheme?.lowercased() == scheme && destination.host?.lowercased() == host
            && destination.port == original.port
    }

    private func decide(_ task: URLSessionTask, _ request: URLRequest) -> URLRequest? {
        Self.staysOnOrigin(from: task.originalRequest?.url, to: request.url) ? request : nil
    }

    // completionHandler の型が Apple の SDK と swift-corelibs-foundation で違う
    #if canImport(FoundationNetworking)
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(decide(task, request))
    }
    #else
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(decide(task, request))
    }
    #endif
}
