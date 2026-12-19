public enum FuzzyMatcher {
    private static let prefixBonus = 10
    private static let wordBoundaryBonus = 5
    private static let consecutiveBonus = 3

    /// 左から貪欲に部分列一致を取り、位置に応じて加減点する
    public static func score(query: String, candidate: String) -> Int? {
        let query = Array(query)
        let chars = Array(candidate)
        guard !query.isEmpty else { return nil }

        var score = 0
        var searchFrom = 0
        var previousMatch: Int?
        for q in query {
            guard let index = (searchFrom..<chars.count).first(where: { equalsIgnoringCase(chars[$0], q) }) else {
                return nil
            }
            if index == 0 {
                score += prefixBonus
            } else if isWordBoundary(chars, at: index) {
                score += wordBoundaryBonus
            }
            if let previous = previousMatch {
                if index == previous + 1 {
                    score += consecutiveBonus
                } else {
                    score -= index - previous - 1
                }
            }
            previousMatch = index
            searchFrom = index + 1
        }
        return score
    }

    private static func equalsIgnoringCase(_ a: Character, _ b: Character) -> Bool {
        a == b || a.lowercased() == b.lowercased()
    }

    private static func isWordBoundary(_ chars: [Character], at index: Int) -> Bool {
        let previous = chars[index - 1]
        if previous == " " || previous == "-" || previous == "_" || previous == "." {
            return true
        }
        return chars[index].isUppercase && previous.isLowercase
    }
}
