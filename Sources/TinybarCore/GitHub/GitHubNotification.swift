import Foundation

public struct GitHubNotification: Decodable, Equatable, Sendable {
    public var id: String
    /// thread の API URL。スレッド既読化に使う
    public var url: URL
    public var subject: Subject
    public var repository: Repository

    public init(id: String, url: URL, subject: Subject, repository: Repository) {
        self.id = id
        self.url = url
        self.subject = subject
        self.repository = repository
    }

    public struct Subject: Decodable, Equatable, Sendable {
        public var title: String
        public var type: String
        /// Discussion や RepositoryInvitation では null
        public var url: URL?
        public var latestCommentURL: URL?

        public init(title: String, type: String, url: URL?, latestCommentURL: URL?) {
            self.title = title
            self.type = type
            self.url = url
            self.latestCommentURL = latestCommentURL
        }

        enum CodingKeys: String, CodingKey {
            case title, type, url
            case latestCommentURL = "latest_comment_url"
        }
    }

    public struct Repository: Decodable, Equatable, Sendable {
        public var fullName: String
        public var htmlURL: URL?

        public init(fullName: String, htmlURL: URL?) {
            self.fullName = fullName
            self.htmlURL = htmlURL
        }

        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case htmlURL = "html_url"
        }
    }
}
