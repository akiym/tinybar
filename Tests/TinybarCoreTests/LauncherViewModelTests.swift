import Foundation
import Testing

@testable import TinybarCore

#if canImport(CoreGraphics)
import CoreGraphics
#endif

private let python = "/usr/bin/python3"

@MainActor
@Suite struct LauncherViewModelTests {
    let safari = ApplicationEntry(name: "Safari", path: "/Applications/Safari.app")
    let helper = ApplicationEntry(name: "Mac Safari Helper", path: "/Applications/Helper.app")

    private func temporaryURL(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "tinybar-vm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: name)
    }

    private func makeModel() throws -> LauncherViewModel {
        let model = LauncherViewModel()
        model.resolver = QueryResolver(applications: [safari, helper], snippets: [], maxResults: 8)
        model.converter = Converter(timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_US_POSIX"))
        model.queryHistory = QueryHistoryStore(store: JSONStore(url: try temporaryURL("query.json")))
        model.selectionHistory = SelectionHistoryStore(store: JSONStore(url: try temporaryURL("selection.json")))
        return model
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition(), "timed out")
    }

    private func index(of kind: LauncherRow.Kind, in model: LauncherViewModel) -> Int? {
        model.rows.firstIndex { $0.kind == kind }
    }

    // MARK: 選択移動

    // "4142" は hex・base64・char code のどれでも decode できる。Decode が 2 件以上あると、
    // ↑ で Encode 見出しを越えたときに Decode の先頭ではなく末尾に止まることを確かめられる
    @Test func moveSelectionSkipsHeaders() throws {
        let model = try makeModel()
        model.start(mode: .convert)
        model.query = "4142"
        let headers = model.rows.indices.filter { !model.rows[$0].isSelectable }
        try #require(headers.count == 2)
        let lastDecode = headers[1] - 1
        try #require(lastDecode > headers[0] + 1)
        #expect(model.selectedIndex == 0)
        model.moveSelection(by: 1)
        #expect(model.selectedIndex == headers[0] + 1)
        model.selectedIndex = lastDecode
        model.moveSelection(by: 1)
        #expect(model.selectedIndex == headers[1] + 1)
        model.moveUp()
        #expect(model.selectedIndex == lastDecode)
        model.selectedIndex = headers[0] + 1
        model.moveUp()
        #expect(model.selectedIndex == 0)
    }

    @Test func moveSelectionStopsAtEnds() throws {
        let model = try makeModel()
        model.start(mode: .root)
        model.query = "saf"
        let last = model.rows.count - 1
        model.moveSelection(by: 100)
        #expect(model.selectedIndex == last)
        model.moveSelection(by: -100)
        #expect(model.selectedIndex == 0)
    }

    @Test func moveUpAtTopRecallsOlderQueries() throws {
        let model = try makeModel()
        model.queryHistory?.record("first", mode: .root)
        model.queryHistory?.record("second", mode: .root)
        model.start(mode: .root)
        model.moveUp()
        #expect(model.query == "second")
        model.moveUp()
        #expect(model.query == "first")
        model.moveUp()
        #expect(model.query == "first")
    }

    @Test func editingRecalledQueryRestartsFromNewest() throws {
        let model = try makeModel()
        model.queryHistory?.record("first", mode: .root)
        model.queryHistory?.record("second", mode: .root)
        model.start(mode: .root)
        model.moveUp()
        model.moveUp()
        #expect(model.query == "first")
        model.query = "firstx"
        model.moveUp()
        #expect(model.query == "second")
    }

    @Test func historyIsPerMode() throws {
        let model = try makeModel()
        model.queryHistory?.record("root query", mode: .root)
        model.start(mode: .clipboard)
        model.moveUp()
        #expect(model.query == "")
    }

    // MARK: 実行

    @Test func executeRecordsQueryAndSelectionInRoot() throws {
        let model = try makeModel()
        var executed: [LauncherAction] = []
        model.onExecute = { executed.append($0) }
        model.start(mode: .root)
        model.query = "saf"
        let helperIndex = try #require(index(of: .application(helper), in: model))
        model.selectedIndex = helperIndex
        model.executeSelected()
        #expect(executed == [.open(helper)])
        #expect(model.queryHistory?.entries(for: .root) == ["saf"])

        model.start(mode: .root)
        model.query = "saf"
        #expect(model.rows.first?.kind == .application(helper))
    }

    @Test func calculationIsNotLearned() throws {
        let model = try makeModel()
        model.start(mode: .root)
        model.query = "1+2"
        model.executeSelected()
        #expect(model.queryHistory?.entries(for: .root) == ["1+2"])
        #expect(model.selectionHistory?.preferredItems(for: "1+2") == [])
    }

    @Test func selectionIsLearnedOnlyInRoot() throws {
        let model = try makeModel()
        model.resolver = QueryResolver(applications: [], snippets: [Snippet(name: "saf", body: "x")], maxResults: 8)
        model.start(mode: .snippets)
        model.query = "saf"
        model.executeSelected()
        #expect(model.queryHistory?.entries(for: .snippets) == ["saf"])
        #expect(model.selectionHistory?.preferredItems(for: "saf") == [])
    }

    @Test func headerIsNotExecuted() throws {
        let model = try makeModel()
        var executed: [LauncherAction] = []
        model.onExecute = { executed.append($0) }
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        model.selectedIndex = try #require(model.rows.firstIndex { !$0.isSelectable })
        model.executeSelected()
        #expect(executed.isEmpty)
    }

    @Test func spaceExecutesOnlyCommandRowsInRoot() throws {
        let model = try makeModel()
        var executed: [LauncherAction] = []
        model.onExecute = { executed.append($0) }
        model.start(mode: .root)
        model.query = "python"
        model.selectedIndex = try #require(index(of: .command(.python), in: model))
        #expect(model.executeSelectedCommand())
        #expect(executed == [.command(.python)])

        model.query = "saf"
        #expect(!model.executeSelectedCommand())
    }

    // MARK: cmd+Return / ctrl+X

    @Test func alternateInClipboardCopiesOnly() throws {
        let model = try makeModel()
        var executed: [LauncherAction] = []
        model.onExecute = { executed.append($0) }
        let item = ClipboardItem(text: "hello", copiedAt: Date())
        model.clipboardItems = [item]
        model.start(mode: .clipboard)
        #expect(model.executeAlternate())
        #expect(executed == [.copy("hello")])
        model.executeSelected()
        #expect(executed == [.copy("hello"), .paste("hello")])
    }

    @Test func alternateIsIgnoredOutsideClipboardAndConvert() throws {
        let model = try makeModel()
        for mode in [LauncherMode.root, .snippets, .python] {
            model.start(mode: mode)
            #expect(!model.executeAlternate())
        }
    }

    @Test func deleteKeepsSelectionPosition() throws {
        let model = try makeModel()
        let items = ["a", "b", "c"].map { ClipboardItem(text: $0, copiedAt: Date()) }
        var deleted: [ClipboardItem] = []
        model.onDeleteClipboardItem = { deleted.append($0) }
        model.clipboardItems = items
        model.start(mode: .clipboard)
        model.selectedIndex = 1
        #expect(model.deleteSelected())
        #expect(deleted == [items[1]])
        #expect(model.rows.map(\.kind) == [.clipboard(items[0]), .clipboard(items[2])])
        #expect(model.selectedIndex == 1)

        #expect(model.deleteSelected())
        #expect(model.rows.map(\.kind) == [.clipboard(items[0])])
        #expect(model.selectedIndex == 0)
    }

    @Test func deleteIsIgnoredOutsideClipboard() throws {
        let model = try makeModel()
        model.start(mode: .root)
        #expect(!model.deleteSelected())
    }

    // MARK: convert

    @Test func convertGroupsResultsUnderHeaders() throws {
        let model = try makeModel()
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        guard case .conversion(let input) = model.rows.first?.kind else {
            Issue.record("first row is not the input")
            return
        }
        #expect(input.direction == .input)
        #expect(input.text == "aGVsbG8=")
        let headers = model.rows.compactMap { row -> String? in
            if case .header(let title) = row.kind { return title }
            return nil
        }
        #expect(headers == ["Decode", "Encode"])
        let decodeHeader = try #require(index(of: .header("Decode"), in: model))
        let encodeHeader = try #require(index(of: .header("Encode"), in: model))
        for row in model.rows[(decodeHeader + 1)..<encodeHeader] {
            guard case .conversion(let conversion) = row.kind else { continue }
            #expect(conversion.direction == .decode)
        }
        for row in model.rows[(encodeHeader + 1)...] {
            guard case .conversion(let conversion) = row.kind else { continue }
            #expect(conversion.direction == .encode)
        }
    }

    // "!" は base64 の文字集合に無く、hex・uri・html・json・unicode・日時のどれも変換できないので decode は 0 件になる
    @Test func emptyGroupHasNoHeader() throws {
        let model = try makeModel()
        model.start(mode: .convert)
        model.query = "zz!"
        #expect(index(of: .header("Decode"), in: model) == nil)
        #expect(index(of: .header("Encode"), in: model) != nil)
    }

    @Test func convertInputPriority() throws {
        let model = try makeModel()
        model.clipboardText = "Zm9v"
        model.start(mode: .convert)
        #expect(firstInputText(model) == "Zm9v")

        let base64 = try #require(
            model.rows.firstIndex {
                if case .conversion(let c) = $0.kind { return c.direction == .decode && c.name == "base64" }
                return false
            })
        model.selectedIndex = base64
        #expect(model.executeAlternate())
        #expect(model.query == "")
        #expect(firstInputText(model) == "foo")

        model.query = "typed"
        #expect(firstInputText(model) == "typed")
        model.query = ""
        #expect(firstInputText(model) == "foo")
    }

    private func firstInputText(_ model: LauncherViewModel) -> String? {
        guard case .conversion(let conversion)? = model.rows.first?.kind, conversion.direction == .input else {
            return nil
        }
        return conversion.text
    }

    @Test func dumpAndEscape() throws {
        let model = try makeModel()
        var executed: [LauncherAction] = []
        var dismissed = 0
        model.onExecute = { executed.append($0) }
        model.onDismiss = { dismissed += 1 }
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        model.selectedIndex = try #require(
            model.rows.firstIndex {
                if case .conversion(let c) = $0.kind { return c.name == "base64" && c.direction == .decode }
                return false
            })
        model.dumpSelected()
        #expect(model.dump == Data("hello".utf8))
        model.executeSelected()
        #expect(executed == [.copy("68656c6c6f")])

        model.escape()
        #expect(model.dump == nil)
        #expect(dismissed == 0)
        model.escape()
        #expect(dismissed == 1)
    }

    @Test func typingClosesDump() throws {
        let model = try makeModel()
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        model.dumpSelected()
        #expect(model.dump != nil)
        model.query = "aGVsbG8"
        #expect(model.dump == nil)
    }

    // MARK: ライフサイクル

    @Test func startAndResetClearState() throws {
        let model = try makeModel()
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        model.dumpSelected()
        model.reset()
        #expect(model.query == "")
        #expect(model.dump == nil)

        model.query = "aGVsbG8="
        model.start(mode: .root)
        #expect(model.mode == .root)
        #expect(model.query == "")
        #expect(model.rows.isEmpty)
    }

    @Test func rowsChangedIsNotified() throws {
        let model = try makeModel()
        var notified = 0
        model.onRowsChanged = { notified += 1 }
        model.start(mode: .root)
        let afterStart = notified
        #expect(afterStart >= 1)
        model.query = "saf"
        #expect(notified > afterStart)
    }

    @Test func startClearsChainedConversionBuffer() throws {
        let model = try makeModel()
        model.clipboardText = "Zm9v"
        model.start(mode: .convert)
        model.selectedIndex = try #require(
            model.rows.firstIndex {
                if case .conversion(let c) = $0.kind { return c.direction == .decode && c.name == "base64" }
                return false
            })
        #expect(model.executeAlternate())
        #expect(firstInputText(model) == "foo")

        model.start(mode: .convert)
        #expect(model.query == "")
        #expect(firstInputText(model) == "Zm9v")
    }

    @Test func rowsChangedIsNotifiedWhenDumpChanges() throws {
        let model = try makeModel()
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        model.selectedIndex = try #require(
            model.rows.firstIndex {
                if case .conversion(let c) = $0.kind { return c.name == "base64" && c.direction == .decode }
                return false
            })
        var notified = 0
        model.onRowsChanged = { notified += 1 }
        model.dumpSelected()
        #expect(notified == 1)
        model.escape()
        #expect(model.dump == nil)
        #expect(notified == 2)
    }

    // MARK: パネルの高さ

    private func maxContentHeight(_ model: LauncherViewModel) -> CGFloat {
        CGFloat(model.resolver.maxResults) * model.metrics.rowHeight
    }

    @Test func panelHeightIsFieldOnlyWithoutRows() throws {
        let model = try makeModel()
        for mode in [LauncherMode.root, .clipboard, .convert] {
            model.start(mode: mode)
            #expect(model.rows.isEmpty)
            #expect(model.panelHeight == LauncherMetrics.standard.fieldHeight)
        }
        model.position = .top
        #expect(model.panelHeight == LauncherMetrics.menu.fieldHeight)
    }

    @Test func panelHeightFollowsRowsUpToMaxResults() throws {
        let model = try makeModel()
        let metrics = model.metrics
        model.start(mode: .root)
        model.query = "saf"
        try #require(model.rows.count == 2)
        #expect(model.panelHeight == metrics.height(contentHeight: 2 * metrics.rowHeight))

        // convert は見出し行を含み、行数が maxResults を超える
        model.start(mode: .convert)
        model.query = "4142"
        let content = metrics.contentHeight(of: model.rows)
        try #require(content > maxContentHeight(model))
        #expect(model.panelHeight == metrics.height(contentHeight: maxContentHeight(model)))
        model.resolver = QueryResolver(applications: [], snippets: [], maxResults: 20)
        try #require(content < maxContentHeight(model))
        #expect(model.panelHeight == metrics.height(contentHeight: content))
    }

    @Test func clipboardPanelKeepsMaxHeightForPreview() throws {
        let model = try makeModel()
        model.clipboardItems = [ClipboardItem(text: "hello", copiedAt: Date())]
        model.start(mode: .clipboard)
        try #require(model.rows.count == 1)
        #expect(model.panelHeight == model.metrics.height(contentHeight: maxContentHeight(model)))
        model.query = "zzz"
        try #require(model.rows.isEmpty)
        #expect(model.panelHeight == model.metrics.fieldHeight)
    }

    @Test func dumpPanelUsesMaxHeight() throws {
        let model = try makeModel()
        // 行の高さの合計が上限に届かない設定にして、Dump の分岐でしか最大の高さにならないようにする
        model.resolver = QueryResolver(applications: [], snippets: [], maxResults: 20)
        model.start(mode: .convert)
        model.query = "aGVsbG8="
        try #require(model.metrics.contentHeight(of: model.rows) < maxContentHeight(model))
        model.dumpSelected()
        try #require(model.dump != nil)
        #expect(model.panelHeight == model.metrics.height(contentHeight: maxContentHeight(model)))
    }

    // MARK: python

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: python)))
    func enterDuringEvaluationWaitsForCurrentExpression() async throws {
        let model = try makeModel()
        model.evaluator = SafeEvaluator(pythonPath: python)
        var executed: [LauncherAction] = []
        model.onExecute = { executed.append($0) }
        model.start(mode: .python)
        model.query = "1+1"
        try await waitUntil { !model.rows.isEmpty }
        model.query = "2+3"
        model.executeSelected()
        try await waitUntil { !executed.isEmpty }
        #expect(executed == [.copy("5")])
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: python)))
    func pythonErrorBecomesRow() async throws {
        let model = try makeModel()
        model.evaluator = SafeEvaluator(pythonPath: python)
        model.start(mode: .python)
        model.query = "1/0"
        try await waitUntil { !model.rows.isEmpty }
        guard case .pythonError? = model.rows.first?.kind else {
            Issue.record("expected an error row, got \(model.rows)")
            return
        }
    }
}
