import Foundation

public struct LauncherRow: Identifiable, Equatable {
    public enum Kind: Equatable {
        case calculation(EvaluationResult)
        case application(ApplicationEntry)
        case command(Command)
        case snippet(Snippet)
        case clipboard(ClipboardItem)
        case python(EvaluationResult)
        case pythonError(String)
        case conversion(Conversion)
        /// 選択も実行もできない見出し行
        case header(String)

        public init(_ result: SearchResult) {
            self =
                switch result {
                case .calculation(let result): .calculation(result)
                case .application(let app): .application(app)
                case .command(let command): .command(command)
                case .snippet(let snippet): .snippet(snippet)
                }
        }
    }

    public let id: Int
    public let kind: Kind

    public init(id: Int, kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public var title: String {
        switch kind {
        case .calculation(let result): result.value
        case .application(let app): app.name
        case .command(let command): command.title
        case .snippet(let snippet): snippet.name
        case .clipboard(let item): Self.firstLine(item.text)
        case .python(let result): result.value
        case .pythonError(let message): message
        case .conversion(let conversion): Self.firstLine(conversion.text)
        case .header(let title): title
        }
    }

    public var isSelectable: Bool {
        if case .header = kind { return false }
        return true
    }

    /// Enter で実行する動作。見出し行は nil
    public var action: LauncherAction? {
        switch kind {
        case .calculation(let result), .python(let result): .copy(result.value)
        case .pythonError(let message): .copy(message)
        case .conversion(let conversion): .copy(conversion.text)
        case .application(let app): .open(app)
        case .command(let command): .command(command)
        case .snippet(let snippet): .paste(snippet.body)
        case .clipboard(let item): .paste(item.text)
        case .header: nil
        }
    }

    /// ForEach 用の識別子。同じ位置で候補行と見出し行が入れ替わったとき、id(添字)だけだと
    /// LazyVStack が同じセルを使い回して前の候補を描いたままにするので、種類を含めて別のビューとして作り直させる
    public enum ViewID: Hashable {
        case row(Int)
        case header(Int)
    }

    public var viewID: ViewID {
        isSelectable ? .row(id) : .header(id)
    }

    public var subtitle: String? {
        switch kind {
        case .application(let app): app.path
        case .snippet(let snippet): Self.firstLine(snippet.body)
        case .calculation, .command, .clipboard, .python, .pythonError, .conversion, .header: nil
        }
    }

    public var badge: String {
        switch kind {
        case .calculation(let result): result.name ?? "Calc"
        case .application: "App"
        case .command: "Command"
        case .snippet: "Snippet"
        case .clipboard: "Clipboard"
        case .python(let result): result.name ?? "Python"
        case .pythonError: "Error"
        case .conversion(let conversion):
            // 方向は Decode / Encode の見出し行が示すので、関数名だけにする
            conversion.direction == .input ? "Input" : conversion.name ?? ""
        case .header: ""
        }
    }

    /// root モードの選択履歴に使うキー。学習しない行は nil
    public var selectionKey: String? {
        switch kind {
        case .application(let app): SearchResult.application(app).selectionKey
        case .command(let command): SearchResult.command(command).selectionKey
        case .snippet(let snippet): SearchResult.snippet(snippet).selectionKey
        case .calculation, .clipboard, .python, .pythonError, .conversion, .header: nil
        }
    }

    public var iconPath: String? {
        if case .application(let app) = kind { return app.path }
        return nil
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.trimmingCharacters(in: .whitespaces)
    }
}
