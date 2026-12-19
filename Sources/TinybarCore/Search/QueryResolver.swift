import Foundation

public enum SearchResult: Hashable, Sendable {
    case calculation(EvaluationResult)
    case application(ApplicationEntry)
    case command(Command)
    case snippet(Snippet)

    /// 選択履歴で候補を同定するキー。計算結果は学習対象にしないので nil。
    /// selection_history に保存されるので、形を変えると学習済みの選択が効かなくなる
    public var selectionKey: String? {
        switch self {
        case .calculation: nil
        case .application(let app): "app:\(app.path)"
        case .command(let command): "command:\(command.rawValue)"
        case .snippet(let snippet): "snippet:\(snippet.name)"
        }
    }
}

public struct QueryResolver: Sendable {
    public var applications: [ApplicationEntry]
    public var snippets: [Snippet]
    /// アプリの表示名から別名への対応
    public var applicationAliases: [String: [String]]
    /// 候補に出すコマンド。状態によって出し分けたいものは呼び出し側が絞る
    public var commands: [Command]
    public var maxResults: Int

    public init(
        applications: [ApplicationEntry],
        snippets: [Snippet],
        applicationAliases: [String: [String]] = [:],
        commands: [Command] = Command.allCases,
        maxResults: Int
    ) {
        self.applications = applications
        self.snippets = snippets
        self.applicationAliases = applicationAliases
        self.commands = commands
        self.maxResults = maxResults
    }

    /// preferred は先頭に持ち上げたい候補の selectionKey。その順で、クエリにヒットするものだけを計算結果の直後に並べる
    public func resolve(_ query: String, preferred: [String] = []) -> [SearchResult] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }

        var results: [SearchResult] = []
        if Calculator.looksLikeExpression(query), let value = try? Calculator.evaluate(query) {
            results.append(contentsOf: Calculator.results(for: value).map { .calculation($0) })
        }

        // 同点は アプリ → コマンド → スニペット。コマンド同士は定義順にして、モードに入るコマンドを先に保つ。それ以外はタイトル順
        var scored: [ScoredResult] = []
        for app in applications {
            let candidates = [app.name] + (applicationAliases[app.name] ?? [])
            if let score = Self.bestScore(query: query, candidates: candidates) {
                scored.append(ScoredResult(result: .application(app), score: score, kind: 0, order: 0, title: app.name))
            }
        }
        for (index, command) in commands.enumerated() {
            if let score = Self.bestScore(query: query, candidates: [command.title] + command.keywords) {
                scored.append(
                    ScoredResult(result: .command(command), score: score, kind: 1, order: index, title: command.title))
            }
        }
        for snippet in snippets {
            if let score = Self.bestScore(query: query, candidates: [snippet.name] + snippet.keywords) {
                scored.append(
                    ScoredResult(result: .snippet(snippet), score: score, kind: 2, order: 0, title: snippet.name))
            }
        }
        scored.sort { $0.ranks(before: $1) }
        let ranked = scored.map(\.result)
        let lifted = preferred.compactMap { key in ranked.first { $0.selectionKey == key } }
        results.append(contentsOf: lifted)
        results.append(contentsOf: ranked.filter { !lifted.contains($0) })
        return Array(results.prefix(maxResults))
    }

    /// 空クエリなら定義順のまま全件。それ以外はスコア順(同点は定義順)
    public func filterSnippets(_ query: String) -> [Snippet] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return snippets }
        return Self.ranked(snippets, query: query) { [$0.name] + $0.keywords }
    }

    public static func filterClipboard(_ items: [ClipboardItem], query: String) -> [ClipboardItem] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return ranked(items, query: query) { [$0.text] }
    }

    private static func ranked<T>(_ values: [T], query: String, candidates: (T) -> [String]) -> [T] {
        values.indices
            .compactMap { index in
                bestScore(query: query, candidates: candidates(values[index])).map { (index: index, score: $0) }
            }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .map { values[$0.index] }
    }

    private static func bestScore(query: String, candidates: [String]) -> Int? {
        candidates.compactMap { FuzzyMatcher.score(query: query, candidate: $0) }.max()
    }
}

private struct ScoredResult {
    var result: SearchResult
    var score: Int
    var kind: Int
    var order: Int
    var title: String

    func ranks(before other: ScoredResult) -> Bool {
        if score != other.score { return score > other.score }
        if kind != other.kind { return kind < other.kind }
        if order != other.order { return order < other.order }
        return title.lowercased() < other.title.lowercased()
    }
}
