import Testing

@testable import TinybarCore

@Suite struct FuzzyMatcherTests {
    @Test func nonSubsequenceIsNil() {
        #expect(FuzzyMatcher.score(query: "xyz", candidate: "Safari") == nil)
        #expect(FuzzyMatcher.score(query: "safarii", candidate: "Safari") == nil)
    }

    @Test func emptyQueryIsNil() {
        #expect(FuzzyMatcher.score(query: "", candidate: "Safari") == nil)
    }

    @Test func caseInsensitive() {
        #expect(FuzzyMatcher.score(query: "SAF", candidate: "safari") != nil)
        #expect(FuzzyMatcher.score(query: "saf", candidate: "SAFARI") != nil)
    }

    @Test func prefixBeatsWordBoundaryBeatsScattered() throws {
        let prefix = try #require(FuzzyMatcher.score(query: "saf", candidate: "Safari"))
        let boundary = try #require(FuzzyMatcher.score(query: "saf", candidate: "Mac Safari"))
        let scattered = try #require(FuzzyMatcher.score(query: "sfr", candidate: "Safari"))
        #expect(prefix > boundary)
        #expect(boundary > scattered)
    }

    @Test func initialsMatchWordBoundaries() throws {
        let initials = try #require(FuzzyMatcher.score(query: "vs", candidate: "Visual Studio Code"))
        let buried = try #require(FuzzyMatcher.score(query: "vs", candidate: "Previews"))
        #expect(initials > buried)
    }

    @Test func camelCaseIsWordBoundary() throws {
        let camel = try #require(FuzzyMatcher.score(query: "ic", candidate: "iCloud"))
        let plain = try #require(FuzzyMatcher.score(query: "ic", candidate: "music"))
        #expect(camel > plain)
    }

    @Test func exactScores() {
        // 先頭一致 10 + 連続 3 + 連続 3
        #expect(FuzzyMatcher.score(query: "saf", candidate: "Safari") == 16)
        // 単語境界 5 + 連続 3 + 連続 3
        #expect(FuzzyMatcher.score(query: "saf", candidate: "Mac Safari") == 11)
    }

    @Test func japaneseSubsequence() {
        #expect(FuzzyMatcher.score(query: "メモ", candidate: "スティッキーメモ") != nil)
    }
}
