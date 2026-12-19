import AppKit
import Foundation
import Testing
import TinybarCore

@testable import tinybar

@MainActor
@Suite(.timeLimit(.minutes(1))) struct ClipboardTests {
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("com.akiym.tinybar.tests.\(UUID().uuidString)"))
    }

    @Test func watcherReportsPlainText() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(pasteboard: pasteboard) { copied.values.append($0) }
        watcher.tick()
        #expect(copied.values.isEmpty)

        pasteboard.clearContents()
        pasteboard.setString("hello", forType: .string)
        watcher.tick()
        #expect(copied.values == ["hello"])
        watcher.tick()
        #expect(copied.values == ["hello"])
    }

    @Test func watcherIgnoresConcealedAndBlank() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(pasteboard: pasteboard) { copied.values.append($0) }

        pasteboard.clearContents()
        pasteboard.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
        pasteboard.setString("secret", forType: .string)
        watcher.tick()

        pasteboard.clearContents()
        pasteboard.setString("  \n\t", forType: .string)
        watcher.tick()

        #expect(copied.values.isEmpty)
    }

    @Test func watcherIgnoresOversizedText() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(pasteboard: pasteboard) { copied.values.append($0) }

        pasteboard.clearContents()
        pasteboard.setString(String(repeating: "a", count: ClipboardHistory.maxTextBytes + 1), forType: .string)
        watcher.tick()

        #expect(copied.values.isEmpty)
    }

    private var stripUTM: ClipboardRewriter {
        ClipboardRewriter(rules: [
            ClipboardRewriteRule(applications: ["com.openai.chat"], stripQueryParameters: ["utm_source"])
        ])
    }

    @Test func watcherRewritesPasteboardAndReportsOnce() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(
            pasteboard: pasteboard, frontmostBundleID: { "com.openai.chat" }, onCopy: { copied.values.append($0) })
        watcher.rewriter = stripUTM

        pasteboard.clearContents()
        pasteboard.setString("https://example.com/a?utm_source=chatgpt.com", forType: .string)
        watcher.tick()
        #expect(pasteboard.string(forType: .string) == "https://example.com/a")
        #expect(copied.values == ["https://example.com/a"])

        // 書き戻しで changeCount が進んでも自分の書き込みを拾い直さない
        watcher.tick()
        #expect(copied.values == ["https://example.com/a"])
    }

    @Test func watcherLeavesOtherApplicationsAlone() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(
            pasteboard: pasteboard, frontmostBundleID: { "com.apple.Safari" }, onCopy: { copied.values.append($0) })
        watcher.rewriter = stripUTM

        pasteboard.clearContents()
        pasteboard.setString("https://example.com/a?utm_source=chatgpt.com", forType: .string)
        watcher.tick()
        #expect(pasteboard.string(forType: .string) == "https://example.com/a?utm_source=chatgpt.com")
        #expect(copied.values == ["https://example.com/a?utm_source=chatgpt.com"])
    }

    @Test func deactivationChecksWithTheDeactivatedApplication() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        // コピー直後に切り替えたので、検出時点の前面アプリは切り替え先のブラウザ
        let watcher = ClipboardWatcher(
            pasteboard: pasteboard, frontmostBundleID: { "com.apple.Safari" }, onCopy: { copied.values.append($0) })
        watcher.rewriter = stripUTM

        pasteboard.clearContents()
        pasteboard.setString("https://example.com/a?utm_source=chatgpt.com", forType: .string)
        watcher.applicationDidDeactivate(bundleID: "com.openai.chat")
        #expect(pasteboard.string(forType: .string) == "https://example.com/a")
        #expect(copied.values == ["https://example.com/a"])

        // 直後の tick は書き戻し済みの内容を拾い直さない
        watcher.tick()
        #expect(copied.values == ["https://example.com/a"])
    }

    @Test func watcherDoesNotRecordBlankRewrite() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(
            pasteboard: pasteboard, frontmostBundleID: { "com.example.a" }, onCopy: { copied.values.append($0) })
        watcher.rewriter = ClipboardRewriter(rules: [
            ClipboardRewriteRule(applications: ["com.example.a"], pattern: ".*")
        ])

        pasteboard.clearContents()
        pasteboard.setString("secret", forType: .string)
        watcher.tick()
        // 空文字の setString は実装によって "" か nil で返るので、どちらでも通す
        #expect((pasteboard.string(forType: .string) ?? "").isEmpty)
        #expect(copied.values.isEmpty)
    }

    @Test func pausedWatcherSkipsCopiesEvenAfterResume() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let copied = Recorder<String>()
        let watcher = ClipboardWatcher(
            pasteboard: pasteboard, frontmostBundleID: { "com.apple.Safari" }, onCopy: { copied.values.append($0) })

        watcher.isPaused = true
        pasteboard.clearContents()
        pasteboard.setString("token", forType: .string)
        watcher.tick()
        #expect(copied.values.isEmpty)

        watcher.isPaused = false
        watcher.tick()
        #expect(copied.values.isEmpty)

        pasteboard.clearContents()
        pasteboard.setString("after", forType: .string)
        watcher.tick()
        #expect(copied.values == ["after"])
    }

    @Test func storeSavesAndTrims() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "tinybar-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ClipboardStore(store: JSONStore(url: url), maxItems: 3)
        store.insert("a")
        store.insert("b")
        store.save()
        #expect(JSONStore<ClipboardHistory>(url: url).load()?.items.map(\.text) == ["b", "a"])

        store.applyMaxItems(1)
        store.save()
        #expect(store.items.map(\.text) == ["b"])
        #expect(JSONStore<ClipboardHistory>(url: url).load()?.items.map(\.text) == ["b"])
    }

    @Test func memoryOnlyStoreKeepsItemsInMemory() {
        let store = ClipboardStore(store: nil, maxItems: 3)
        store.insert("a")
        store.save()
        #expect(!store.isPersistent)
        #expect(store.items.map(\.text) == ["a"])
    }

    @Test func attachingStoreMergesSavedHistory() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "tinybar-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var saved = ClipboardHistory()
        saved.insert("old", maxItems: 3, at: Date(timeIntervalSince1970: 1))
        try JSONStore<ClipboardHistory>(url: url).save(saved)

        let store = ClipboardStore(store: nil, maxItems: 3)
        store.insert("new")
        store.store = JSONStore<ClipboardHistory>(url: url)
        #expect(store.isPersistent)
        #expect(store.items.map(\.text) == ["new", "old"])
        #expect(JSONStore<ClipboardHistory>(url: url).load()?.items.map(\.text) == ["new", "old"])

        store.store = nil
        store.insert("later")
        store.save()
        #expect(JSONStore<ClipboardHistory>(url: url).load()?.items.map(\.text) == ["new", "old"])
    }
}
