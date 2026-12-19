import Testing

@testable import TinybarCore

@Suite struct ClipboardRewriterTests {
    let chatgpt = "com.openai.chat"
    var stripUTM: ClipboardRewriter {
        ClipboardRewriter(rules: [ClipboardRewriteRule(applications: [chatgpt], stripQueryParameters: ["utm_source"])])
    }

    @Test func stripsOnlyQueryParameterAndQuestionMark() {
        #expect(
            stripUTM.rewrite("https://example.com/a?utm_source=chatgpt.com", bundleID: chatgpt)
                == "https://example.com/a")
    }

    @Test func stripsMiddleParameterKeepingOthersAndFragment() {
        #expect(
            stripUTM.rewrite("https://example.com/a?x=1&utm_source=chatgpt.com&y=2#top", bundleID: chatgpt)
                == "https://example.com/a?x=1&y=2#top")
    }

    @Test func stripsLeadingParameterFollowedByOthers() {
        #expect(
            stripUTM.rewrite("https://example.com/a?utm_source=chatgpt.com&y=2", bundleID: chatgpt)
                == "https://example.com/a?y=2")
    }

    @Test func stripKeepsPercentEncoding() {
        #expect(
            stripUTM.rewrite("https://example.com/?q=a%2Bb%20c&utm_source=chatgpt.com", bundleID: chatgpt)
                == "https://example.com/?q=a%2Bb%20c")
    }

    @Test func stripTrimsSurroundingWhitespace() {
        #expect(
            stripUTM.rewrite("  https://example.com/a?utm_source=chatgpt.com\n", bundleID: chatgpt)
                == "https://example.com/a")
    }

    @Test func stripIgnoresTextThatIsNotWholeURL() {
        #expect(stripUTM.rewrite("see https://example.com/a?utm_source=chatgpt.com please", bundleID: chatgpt) == nil)
        #expect(stripUTM.rewrite("/path?utm_source=chatgpt.com", bundleID: chatgpt) == nil)
        #expect(stripUTM.rewrite("mailto:a@example.com?utm_source=x", bundleID: chatgpt) == nil)
    }

    @Test func stripLeavesTextThatStartsWithURLButContinues() {
        #expect(
            stripUTM.rewrite(
                "https://a.com/x?utm_source=chatgpt.com\nhttps://b.com/y?utm_source=chatgpt.com", bundleID: chatgpt)
                == nil)
        #expect(stripUTM.rewrite("https://example.com/a?utm_source=chatgpt.com を参照", bundleID: chatgpt) == nil)
        #expect(stripUTM.rewrite("https://a.com/x?q=1&utm_source=chatgpt.com see also this", bundleID: chatgpt) == nil)
    }

    @Test func stripPercentEncodesNonASCIIPath() {
        #expect(
            stripUTM.rewrite("https://ja.wikipedia.org/wiki/東京?utm_source=chatgpt.com", bundleID: chatgpt)
                == "https://ja.wikipedia.org/wiki/%E6%9D%B1%E4%BA%AC")
    }

    @Test func stripLeavesURLWithoutTheParameterAlone() {
        #expect(stripUTM.rewrite("https://example.com/a?x=1", bundleID: chatgpt) == nil)
        #expect(stripUTM.rewrite("https://example.com/a", bundleID: chatgpt) == nil)
    }

    @Test func regexReplacementDefaultsToDeletion() {
        let rewriter = ClipboardRewriter(rules: [ClipboardRewriteRule(applications: [chatgpt], pattern: "\\s+$")])
        #expect(rewriter.rewrite("hello   \n", bundleID: chatgpt) == "hello")
    }

    @Test func regexReplacementUsesCaptureGroups() {
        let rewriter = ClipboardRewriter(rules: [
            ClipboardRewriteRule(applications: [chatgpt], pattern: "^(\\w+)=(\\w+)$", replacement: "$2=$1")
        ])
        #expect(rewriter.rewrite("key=value", bundleID: chatgpt) == "value=key")
    }

    @Test func unmatchedOrUnknownApplicationYieldsNil() {
        #expect(stripUTM.rewrite("https://example.com/a?utm_source=chatgpt.com", bundleID: "com.apple.Safari") == nil)
        #expect(stripUTM.rewrite("https://example.com/a?utm_source=chatgpt.com", bundleID: nil) == nil)
    }

    @Test func rulesApplyInOrderWithinAndAcrossRules() {
        let rewriter = ClipboardRewriter(rules: [
            ClipboardRewriteRule(
                applications: [chatgpt], stripQueryParameters: ["utm_source"], pattern: "^https://",
                replacement: "http://"),
            ClipboardRewriteRule(applications: [chatgpt], pattern: "example", replacement: "sample"),
            ClipboardRewriteRule(applications: ["com.other"], pattern: ".*", replacement: "never"),
        ])
        #expect(
            rewriter.rewrite("https://example.com/a?utm_source=chatgpt.com", bundleID: chatgpt) == "http://sample.com/a"
        )
    }

    @Test func noChangeYieldsNil() {
        let rewriter = ClipboardRewriter(rules: [ClipboardRewriteRule(applications: [chatgpt], pattern: "zzz")])
        #expect(rewriter.rewrite("hello", bundleID: chatgpt) == nil)
        #expect(ClipboardRewriter().rewrite("hello", bundleID: chatgpt) == nil)
    }
}
