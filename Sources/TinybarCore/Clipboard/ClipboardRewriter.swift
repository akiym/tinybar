import Foundation

public struct ClipboardRewriter: Sendable {
    public var rules: [ClipboardRewriteRule]

    public init(rules: [ClipboardRewriteRule] = []) {
        self.rules = rules
    }

    /// bundleID のアプリ向けのルールを config の順に重ねがけする。変化がなければ nil
    public func rewrite(_ text: String, bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        var result = text
        for rule in rules where rule.applications.contains(bundleID) {
            if !rule.stripQueryParameters.isEmpty {
                result = Self.strippingQueryParameters(rule.stripQueryParameters, from: result)
            }
            if let pattern = rule.pattern, let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: rule.replacement)
            }
        }
        return result == text ? nil : result
    }

    /// テキスト全体(前後の空白を除く)が scheme と host を持つ URL のときだけ、名前が一致する query item を消す。
    /// それ以外は手を付けずに返す
    static func strippingQueryParameters(_ names: [String], from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // URLComponents は不正な文字を弾かずエンコードして受け入れるので、空白の有無で「全体が 1 つの URL」を担保する
        guard !trimmed.contains(where: \.isWhitespace) else { return text }
        guard var components = URLComponents(string: trimmed),
            components.scheme != nil, components.host != nil,
            let items = components.percentEncodedQueryItems
        else { return text }
        // デコード済みの queryItems を使うと %2B などが組み直しで変わるので、percent-encoded のまま出し入れする
        let kept = items.filter { !names.contains($0.name) }
        guard kept.count != items.count else { return text }
        components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return components.string ?? text
    }
}
