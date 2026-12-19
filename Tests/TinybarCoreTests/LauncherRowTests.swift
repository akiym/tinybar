import Foundation
import Testing

@testable import TinybarCore

@Suite struct LauncherRowTests {
    let app = ApplicationEntry(name: "Safari", path: "/Applications/Safari.app")

    @Test func applicationRow() {
        let row = LauncherRow(id: 3, kind: .application(app))
        #expect(row.title == "Safari")
        #expect(row.subtitle == "/Applications/Safari.app")
        #expect(row.badge == "App")
        #expect(row.selectionKey == "app:/Applications/Safari.app")
        #expect(row.iconPath == "/Applications/Safari.app")
        #expect(row.isSelectable)
        #expect(row.viewID == .row(3))
    }

    @Test func clipboardTitleIsTrimmedFirstLine() {
        let item = ClipboardItem(text: "  first line  \nsecond", copiedAt: Date(timeIntervalSince1970: 0))
        let row = LauncherRow(id: 0, kind: .clipboard(item))
        #expect(row.title == "first line")
        #expect(row.badge == "Clipboard")
        #expect(row.selectionKey == nil)
        #expect(row.iconPath == nil)
    }

    @Test func headerIsNotSelectable() {
        let row = LauncherRow(id: 1, kind: .header("Decode"))
        #expect(!row.isSelectable)
        #expect(row.title == "Decode")
        #expect(row.viewID == .header(1))
    }

    @Test func displayFieldsPerKind() {
        #expect(LauncherRow(id: 0, kind: .command(.python)).badge == "Command")
        #expect(LauncherRow(id: 0, kind: .command(.python)).selectionKey == "command:python")
        #expect(LauncherRow(id: 0, kind: .snippet(Snippet(name: "sig", body: "a\nb"))).subtitle == "a")
        #expect(LauncherRow(id: 0, kind: .calculation(EvaluationResult(name: "hex", value: "0x3"))).badge == "hex")
        #expect(LauncherRow(id: 0, kind: .calculation(EvaluationResult(value: "3.5"))).badge == "Calc")
        #expect(LauncherRow(id: 0, kind: .python(EvaluationResult(value: "1"))).badge == "Python")
        #expect(LauncherRow(id: 0, kind: .pythonError("boom")).badge == "Error")
        let input = Conversion(direction: .input, name: nil, data: Data("x".utf8))
        let decoded = Conversion(direction: .decode, name: "base64", data: Data("y".utf8))
        #expect(LauncherRow(id: 0, kind: .conversion(input)).badge == "Input")
        #expect(LauncherRow(id: 0, kind: .conversion(decoded)).badge == "base64")
    }

    @Test func actionPerKind() {
        let item = ClipboardItem(text: "a\nb", copiedAt: Date(timeIntervalSince1970: 0))
        let decoded = Conversion(direction: .decode, name: "base64", data: Data("y".utf8))
        #expect(LauncherRow(id: 0, kind: .application(app)).action == .open(app))
        #expect(LauncherRow(id: 0, kind: .command(.python)).action == .command(.python))
        #expect(LauncherRow(id: 0, kind: .snippet(Snippet(name: "sig", body: "a\nb"))).action == .paste("a\nb"))
        #expect(LauncherRow(id: 0, kind: .clipboard(item)).action == .paste("a\nb"))
        #expect(
            LauncherRow(id: 0, kind: .calculation(EvaluationResult(name: "hex", value: "0x3"))).action == .copy("0x3"))
        #expect(LauncherRow(id: 0, kind: .python(EvaluationResult(value: "1"))).action == .copy("1"))
        #expect(LauncherRow(id: 0, kind: .pythonError("boom")).action == .copy("boom"))
        #expect(LauncherRow(id: 0, kind: .conversion(decoded)).action == .copy("y"))
        #expect(LauncherRow(id: 0, kind: .header("Decode")).action == nil)
    }

    @Test func metricsHeights() {
        let metrics = LauncherMetrics.standard
        #expect(metrics.height(contentHeight: 0) == metrics.fieldHeight)
        #expect(metrics.height(contentHeight: 88) == metrics.fieldHeight + 1 + 88)
        let rows = [LauncherRow(id: 0, kind: .command(.python)), LauncherRow(id: 1, kind: .header("Encode"))]
        #expect(metrics.contentHeight(of: rows) == metrics.rowHeight + metrics.headerRowHeight)
        #expect(LauncherMetrics.menu.rowHeight < LauncherMetrics.standard.rowHeight)
    }
}
