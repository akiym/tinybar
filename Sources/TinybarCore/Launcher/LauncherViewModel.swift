import Foundation
import Observation

#if canImport(CoreGraphics)
// macOS 27 SDK では Foundation が CoreGraphics を再エクスポートしないため、CGFloat を使うには明示的に import する
import CoreGraphics
#endif

@MainActor
@Observable
public final class LauncherViewModel {
    public init() {}

    public var mode: LauncherMode = .root
    /// パネルの出る位置。角丸の形が変わるのでビューからも見る
    public var position: LauncherPosition = .center
    public var metrics: LauncherMetrics { position == .top ? .menu : .standard }
    /// 変わるたびに一覧を作り直す
    public var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    public private(set) var rows: [LauncherRow] = []
    public var selectedIndex = 0
    /// show() のたびに進め、ビュー側でフォーカス要求として観測する
    public var focusRequest = 0
    public var resolver = QueryResolver(applications: [], snippets: [], maxResults: ConfigLoader.defaultMaxResults)
    public var clipboardItems: [ClipboardItem] = []
    public var evaluator = SafeEvaluator(pythonPath: ConfigLoader.defaultPythonPath)
    public var converter = Converter()
    /// convert モードに入った時点のクリップボード。空入力時の既定の入力になる
    public var clipboardText: String?
    /// Convert で連鎖した直前の結果。query が空のときクリップボードより優先する
    private var conversionBuffer: Data?
    /// 非 nil のとき一覧の代わりに Dump を表示する
    public var dump: Data? {
        didSet { onRowsChanged() }
    }
    @ObservationIgnored private var evaluation: Task<Void, Never>?
    public var queryHistory: QueryHistoryStore?
    public var selectionHistory: SelectionHistoryStore?
    /// 履歴を何件目まで戻ったか。nil なら辿っていない
    private var historyCursor: Int?
    /// 履歴から入力欄に置いた文字列。ユーザーが編集したことを検出するために持つ
    private var recalledQuery: String?

    public var onExecute: (LauncherAction) -> Void = { _ in }
    public var onDismiss: () -> Void = {}
    /// rows か dump が変わったあとに呼ぶ。ウィンドウの高さを合わせ直すためのもの
    public var onRowsChanged: () -> Void = {}
    public var onDeleteClipboardItem: (ClipboardItem) -> Void = { _ in }

    public func start(mode: LauncherMode) {
        self.mode = mode
        conversionBuffer = nil
        reset()
    }

    /// 閉じるときにも呼ぶ。実行中の評価を止め、入力を消して一覧を作り直す
    public func reset() {
        // モードを変えたあとに前のモードの評価結果が届いて、一覧を上書きしないようにする
        cancelEvaluation()
        clearQuery()
    }

    /// 入力を空にして一覧を作り直す。既に空だと query の didSet が走らないので、そのときは直接作り直す
    private func clearQuery() {
        if query.isEmpty {
            refresh()
        } else {
            query = ""
        }
    }

    private func refresh() {
        // 入力し直したら Dump を閉じて新しい一覧を見せる
        if dump != nil { dump = nil }
        // 履歴から置いた文字列を書き換えたら、次の ↑ は最新の履歴からやり直す
        if query != recalledQuery {
            historyCursor = nil
            recalledQuery = nil
        }
        switch mode {
        case .root:
            let preferred = selectionHistory?.preferredItems(for: query) ?? []
            setRows(resolver.resolve(query, preferred: preferred).map(LauncherRow.Kind.init))
        case .clipboard:
            setRows(QueryResolver.filterClipboard(clipboardItems, query: query).map { .clipboard($0) })
        case .snippets:
            setRows(resolver.filterSnippets(query).map { .snippet($0) })
        case .python:
            evaluatePython()
        case .convert:
            setRows(convertRows())
        }
    }

    /// 見出し行は飛ばして delta 個ぶん選択を動かす
    public func moveSelection(by delta: Int) {
        guard !rows.isEmpty, dump == nil, delta != 0 else { return }
        let step = delta.signum()
        var index = selectedIndex
        for _ in 0..<abs(delta) {
            guard let next = selectableIndex(from: index, step: step) else { break }
            index = next
        }
        selectedIndex = index
    }

    /// ↑ / ctrl+P。これ以上上に選べる行がなければ入力履歴を古い方へ辿る
    public func moveUp() {
        guard dump == nil else { return }
        if selectableIndex(from: selectedIndex, step: -1) != nil {
            moveSelection(by: -1)
        } else {
            recallPreviousQuery()
        }
    }

    private func selectableIndex(from index: Int, step: Int) -> Int? {
        var candidate = index + step
        while rows.indices.contains(candidate) {
            if rows[candidate].isSelectable { return candidate }
            candidate += step
        }
        return nil
    }

    private func recallPreviousQuery() {
        guard let entries = queryHistory?.entries(for: mode) else { return }
        let next = (historyCursor ?? -1) + 1
        guard entries.indices.contains(next) else { return }
        historyCursor = next
        recalledQuery = entries[next]
        query = entries[next]
    }

    public func executeSelected() {
        if let dump {
            queryHistory?.record(query, mode: mode)
            onExecute(.copy(Hexdump.hexString(dump)))
            return
        }
        if mode == .python, let evaluation {
            // 評価中の Enter は画面に残っている前の式の結果ではなく、今の式の結果をコピーしたいので完了を待つ
            Task { [weak self] in
                await evaluation.value
                guard let self, self.mode == .python, self.evaluation == nil else { return }
                self.executeSelected()
            }
            return
        }
        guard let row = selectedRow, let action = row.action else { return }
        queryHistory?.record(query, mode: mode)
        if mode == .root, let key = row.selectionKey {
            selectionHistory?.record(query: query, item: key)
        }
        onExecute(action)
    }

    /// Space。root で Command 行を選んでいるときだけ Enter と同じに実行する。それ以外は入力として空白を通す
    @discardableResult
    public func executeSelectedCommand() -> Bool {
        guard mode == .root, case .command? = selectedRow?.kind else { return false }
        executeSelected()
        return true
    }

    /// cmd+Return。clipboard ならコピーだけ、convert なら選択行を次の入力にする。他のモードでは何もしない
    @discardableResult
    public func executeAlternate() -> Bool {
        switch mode {
        case .clipboard:
            copySelected()
            return true
        case .convert:
            convertSelected()
            return true
        case .root, .snippets, .python:
            return false
        }
    }

    /// 選択中の行。Dump 表示中や行がないときは nil
    private var selectedRow: LauncherRow? {
        guard dump == nil, rows.indices.contains(selectedIndex) else { return nil }
        return rows[selectedIndex]
    }

    /// プレビューに出す項目。clipboard モードで行を選んでいるときだけ非 nil
    public var selectedClipboardItem: ClipboardItem? {
        guard mode == .clipboard, case .clipboard(let item)? = selectedRow?.kind else { return nil }
        return item
    }

    public var panelHeight: CGFloat {
        let maxContentHeight = CGFloat(max(resolver.maxResults, 1)) * metrics.rowHeight
        let contentHeight: CGFloat
        if dump != nil {
            contentHeight = maxContentHeight
        } else if mode == .clipboard {
            // clipboard はプレビューの高さを確保するため、候補が少なくても最大行数ぶんの高さにする
            contentHeight = rows.isEmpty ? 0 : maxContentHeight
        } else {
            contentHeight = min(metrics.contentHeight(of: rows), maxContentHeight)
        }
        return metrics.height(contentHeight: contentHeight)
    }

    /// clipboard モードでは選択行をペーストせずコピーだけする
    public func copySelected() {
        guard let item = selectedClipboardItem else { return }
        queryHistory?.record(query, mode: mode)
        onExecute(.copy(item.text))
    }

    /// ctrl+X。clipboard モードで選択行を履歴から消し、消した位置に選択を残す。clipboard モード以外では false
    @discardableResult
    public func deleteSelected() -> Bool {
        guard mode == .clipboard else { return false }
        guard case .clipboard(let item)? = selectedRow?.kind else { return true }
        onDeleteClipboardItem(item)
        clipboardItems.removeAll { $0.text == item.text }
        let index = selectedIndex
        refresh()
        selectedIndex = min(index, max(rows.count - 1, 0))
        return true
    }

    /// 選択行を次の入力にして一覧を作り直す(convert のみ)
    public func convertSelected() {
        guard let conversion = selectedConversion else { return }
        conversionBuffer = conversion.data
        clearQuery()
    }

    public func dumpSelected() {
        guard let conversion = selectedConversion else { return }
        dump = conversion.data
    }

    /// Esc。Dump 表示中なら一覧へ戻り、それ以外は閉じる
    public func escape() {
        if dump != nil {
            dump = nil
        } else {
            onDismiss()
        }
    }

    private var selectedConversion: Conversion? {
        guard mode == .convert, case .conversion(let conversion)? = selectedRow?.kind else { return nil }
        return conversion
    }

    /// Input 行のあとに Decode / Encode の見出しを挟んで結果を並べる。結果がないグループは見出しも出さない
    private func convertRows() -> [LauncherRow.Kind] {
        let conversions = convertInput()
        var kinds = conversions.filter { $0.direction == .input }.map { LauncherRow.Kind.conversion($0) }
        for (direction, title) in [(Conversion.Direction.decode, "Decode"), (.encode, "Encode")] {
            let group = conversions.filter { $0.direction == direction }
            guard !group.isEmpty else { continue }
            kinds.append(.header(title))
            kinds += group.map { .conversion($0) }
        }
        return kinds
    }

    private func convertInput() -> [Conversion] {
        let input: Data?
        if !query.isEmpty {
            input = Data(query.utf8)
        } else {
            input = conversionBuffer ?? clipboardText.map { Data($0.utf8) }
        }
        guard let input, !input.isEmpty else { return [] }
        return converter.convert(input)
    }

    private func setRows(_ kinds: [LauncherRow.Kind]) {
        rows = kinds.enumerated().map { LauncherRow(id: $0.offset, kind: $0.element) }
        selectedIndex = rows.firstIndex(where: \.isSelectable) ?? 0
        onRowsChanged()
    }

    /// 結果が届くまで直前の行を残す。毎キーで一覧が消えてちらつくのを避ける
    private func evaluatePython() {
        cancelEvaluation()
        let expression = query
        guard !expression.trimmingCharacters(in: .whitespaces).isEmpty else {
            setRows([])
            return
        }
        let evaluator = evaluator
        evaluation = Task { [weak self] in
            let kinds: [LauncherRow.Kind]
            do {
                kinds = try await evaluator.evaluate(expression).map { .python($0) }
            } catch is CancellationError {
                return
            } catch {
                kinds = [.pythonError(String(describing: error))]
            }
            guard !Task.isCancelled, let self else { return }
            self.setRows(kinds)
            self.evaluation = nil
        }
    }

    private func cancelEvaluation() {
        evaluation?.cancel()
        evaluation = nil
    }
}
