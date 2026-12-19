import Foundation
import Testing

@testable import TinybarCore

@Suite struct QueryResolverTests {
    let safari = ApplicationEntry(name: "Safari", path: "/Applications/Safari.app")
    let helper = ApplicationEntry(name: "Mac Safari Helper", path: "/Applications/Helper.app")
    let pythonApp = ApplicationEntry(name: "Python", path: "/Applications/Python.app")
    let sig = Snippet(name: "sig", keywords: ["signature"], body: "--")
    let addr = Snippet(name: "addr", keywords: [], body: "Tokyo")

    var resolver: QueryResolver {
        QueryResolver(applications: [safari, helper, pythonApp], snippets: [sig, addr], maxResults: 8)
    }

    @Test func emptyOrBlankQueryYieldsNothing() {
        #expect(resolver.resolve("") == [])
        #expect(resolver.resolve("   ") == [])
    }

    @Test func calculationComesFirst() {
        let results = resolver.resolve("1+2")
        #expect(
            Array(results.prefix(4)) == [
                .calculation(EvaluationResult(name: "dec", value: "3")),
                .calculation(EvaluationResult(name: "hex", value: "0x3")),
                .calculation(EvaluationResult(name: "oct", value: "0o3")),
                .calculation(EvaluationResult(name: "bin", value: "0b11")),
            ])
    }

    @Test func plainIntegerShowsRadixRows() {
        let results = resolver.resolve("42")
        #expect(
            Array(results.prefix(4)) == [
                .calculation(EvaluationResult(name: "dec", value: "42")),
                .calculation(EvaluationResult(name: "hex", value: "0x2a")),
                .calculation(EvaluationResult(name: "oct", value: "0o52")),
                .calculation(EvaluationResult(name: "bin", value: "0b101010")),
            ])
    }

    @Test func plainDecimalIsNotCalculation() {
        #expect(!resolver.resolve("3.14").contains { if case .calculation = $0 { true } else { false } })
    }

    @Test func invalidExpressionHasNoCalculation() {
        #expect(!resolver.resolve("1/0").contains { if case .calculation = $0 { true } else { false } })
    }

    @Test func applicationsRankedByScore() {
        let results = resolver.resolve("saf")
        #expect(results.first == .application(safari))
        #expect(results.contains(.application(helper)))
    }

    @Test func applicationsMatchAliases() {
        let aliased = QueryResolver(
            applications: [safari, helper, pythonApp], snippets: [], applicationAliases: ["Python": ["snake", "py3"]],
            maxResults: 8)
        #expect(aliased.resolve("snake") == [.application(pythonApp)])
        #expect(aliased.resolve("py3").first == .application(pythonApp))
        #expect(aliased.resolve("pyth").first == .application(pythonApp))
        #expect(!resolver.resolve("snake").contains(.application(pythonApp)))
    }

    @Test func aliasForUnknownApplicationIsIgnored() {
        let aliased = QueryResolver(
            applications: [safari], snippets: [], applicationAliases: ["Missing": ["zzz"]], maxResults: 8)
        #expect(aliased.resolve("zzz") == [])
    }

    @Test func commandsMatchTitleAndKeywords() {
        #expect(resolver.resolve("rescan").contains(.command(.rescanApplications)))
        #expect(resolver.resolve("Rescan Applications").contains(.command(.rescanApplications)))
        #expect(resolver.resolve("python").contains(.command(.python)))
        #expect(resolver.resolve("calc").contains(.command(.python)))
        #expect(resolver.resolve("convert").contains(.command(.convert)))
        #expect(resolver.resolve("decode").contains(.command(.convert)))
    }

    @Test func singleLetterLeadsWithPythonOrConvert() {
        let plain = QueryResolver(applications: [safari, helper], snippets: [sig, addr], maxResults: 8)
        #expect(plain.resolve("p").first == .command(.python))
        // "c" は Python の keyword "calc" にも当たるが、同点のコマンドは定義順に並ぶので Convert が先
        #expect(plain.resolve("c").first == .command(.convert))
    }

    @Test func launcherDoesNotOfferModeOrWindowCommands() {
        let plain = QueryResolver(applications: [], snippets: [], maxResults: 8)
        for query in ["snippet", "window", "left", "right", "maximize", "config", "quit"] {
            #expect(!plain.resolve(query).contains { if case .command = $0 { true } else { false } }, "\(query)")
        }
    }

    @Test func clipboardQueryOffersOnlyPauseAndResume() {
        let plain = QueryResolver(applications: [], snippets: [], maxResults: 8)
        let commands = plain.resolve("clipboard").compactMap { if case .command(let c) = $0 { c } else { nil } }
        #expect(Set(commands) == [.pauseClipboard, .resumeClipboard])
        #expect(plain.resolve("pause").contains(.command(.pauseClipboard)))
        #expect(plain.resolve("resume").contains(.command(.resumeClipboard)))
    }

    @Test func commandsCanBeRestricted() {
        let paused = QueryResolver(
            applications: [], snippets: [], commands: Command.allCases.filter { $0 != .pauseClipboard }, maxResults: 8)
        let commands = paused.resolve("clipboard").compactMap { if case .command(let c) = $0 { c } else { nil } }
        #expect(commands == [.resumeClipboard])
        #expect(paused.resolve("python").contains(.command(.python)))
        #expect(QueryResolver(applications: [], snippets: [], maxResults: 8).commands == Command.allCases)
    }

    @Test func snippetsMatchNameAndKeywords() {
        #expect(resolver.resolve("signature").contains(.snippet(sig)))
        #expect(resolver.resolve("addr").contains(.snippet(addr)))
    }

    @Test func tieBreaksApplicationBeforeCommandBeforeSnippet() {
        let results = resolver.resolve("python")
        let appIndex = results.firstIndex(of: .application(pythonApp))
        let commandIndex = results.firstIndex(of: .command(.python))
        #expect(appIndex != nil && commandIndex != nil)
        #expect(appIndex! < commandIndex!)
    }

    @Test func selectionKeysIdentifyResults() {
        #expect(SearchResult.application(safari).selectionKey == "app:/Applications/Safari.app")
        #expect(SearchResult.command(.rescanApplications).selectionKey == "command:rescanApplications")
        #expect(SearchResult.snippet(sig).selectionKey == "snippet:sig")
        #expect(SearchResult.calculation(EvaluationResult(value: "3")).selectionKey == nil)
    }

    @Test func preferredResultsMoveToTopInGivenOrder() {
        // "a" は全アプリ・多くのコマンド・両スニペットにヒットする
        let plain = resolver.resolve("a")
        #expect(plain.first != .snippet(addr))
        let results = resolver.resolve("a", preferred: ["snippet:addr", "app:/Applications/Safari.app"])
        #expect(Array(results.prefix(2)) == [.snippet(addr), .application(safari)])
        #expect(results.count == plain.count)
        #expect(Set(results) == Set(plain))
    }

    @Test func preferredResultsStayBelowCalculation() {
        let results = resolver.resolve("1+2", preferred: ["app:/Applications/Safari.app"])
        #expect(results.first == .calculation(EvaluationResult(name: "dec", value: "3")))
    }

    @Test func preferredResultsMustStillMatchQuery() {
        let results = resolver.resolve(
            "saf", preferred: ["snippet:addr", "app:/Applications/Python.app", "app:/Applications/Safari.app"])
        #expect(results.first == .application(safari))
        #expect(!results.contains(.snippet(addr)))
        #expect(!results.contains(.application(pythonApp)))
    }

    @Test func preferredResultsSurviveMaxResultsCut() {
        let small = QueryResolver(applications: [safari, helper, pythonApp], snippets: [sig, addr], maxResults: 2)
        #expect(!small.resolve("a").contains(.snippet(sig)))
        let results = small.resolve("a", preferred: ["snippet:sig"])
        #expect(results.first == .snippet(sig))
        #expect(results.count == 2)
    }

    @Test func respectsMaxResults() {
        let small = QueryResolver(applications: [safari, helper, pythonApp], snippets: [sig, addr], maxResults: 2)
        #expect(small.resolve("a").count == 2)
        // "+" を含む名前は無いので計算結果だけが残る
        #expect(
            small.resolve("1+1") == [
                .calculation(EvaluationResult(name: "dec", value: "2")),
                .calculation(EvaluationResult(name: "hex", value: "0x2")),
            ])
    }

    @Test func filterSnippetsKeepsOrderWhenEmpty() {
        #expect(resolver.filterSnippets("") == [sig, addr])
        #expect(resolver.filterSnippets("  ") == [sig, addr])
        #expect(resolver.filterSnippets("tok") == [])
        #expect(resolver.filterSnippets("sig") == [sig])
    }

    @Test func filterClipboard() {
        let items = [
            ClipboardItem(text: "hello world", copiedAt: Date()),
            ClipboardItem(text: "https://example.test", copiedAt: Date()),
            ClipboardItem(text: "world peace", copiedAt: Date()),
        ]
        #expect(QueryResolver.filterClipboard(items, query: "") == items)
        #expect(QueryResolver.filterClipboard(items, query: "world").map(\.text) == ["world peace", "hello world"])
        #expect(QueryResolver.filterClipboard(items, query: "zzz") == [])
    }

    @Test func commandTitlesAreUnique() {
        let titles = Command.allCases.map(\.title)
        #expect(Set(titles).count == titles.count)
    }
}
