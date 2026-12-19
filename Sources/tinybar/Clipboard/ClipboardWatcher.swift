import AppKit
import TinybarCore

@MainActor
final class ClipboardWatcher: NSObject {
    // パスワードマネージャ等が付ける「履歴に残すな」の印
    private static let ignoredTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
    ]

    private let pasteboard: NSPasteboard
    private let frontmostBundleID: @MainActor () -> String?
    private let onCopy: @MainActor (String) -> Void
    /// この bundle ID のアプリが前面にある間のコピーは履歴に残さない
    var disabledApplications: Set<String> = []
    var rewriter = ClipboardRewriter()
    /// true の間はペーストボードを読まず履歴にも残さない。changeCount だけ追従させ、再開後に遡って拾わない
    var isPaused = false
    private var timer: Timer?
    private var lastChangeCount: Int

    init(
        pasteboard: NSPasteboard = .general,
        frontmostBundleID: (@MainActor () -> String?)? = nil,
        onCopy: @escaping @MainActor (String) -> Void
    ) {
        self.pasteboard = pasteboard
        self.frontmostBundleID = frontmostBundleID ?? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        self.onCopy = onCopy
        lastChangeCount = pasteboard.changeCount
        super.init()
    }

    func start() {
        stop()
        timer = Timer.scheduledTimer(
            timeInterval: 0.5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDeactivation(_:)),
            name: NSWorkspace.didDeactivateApplicationNotification,
            object: nil
        )
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(
            self, name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    }

    /// ポーリングなのでコピーした瞬間の前面アプリは分からない。検出時点の前面アプリで代用する
    @objc func tick() {
        check(bundleID: frontmostBundleID())
    }

    /// 前面から外れたアプリの bundle ID で一度見る。コピーは切り替えより前に済んでいるので、
    /// 次の tick まで待つと切り替え先のアプリのルールで判定してしまう
    func applicationDidDeactivate(bundleID: String?) {
        check(bundleID: bundleID)
    }

    @objc private func handleDeactivation(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        applicationDidDeactivate(bundleID: app?.bundleIdentifier)
    }

    private func check(bundleID: String?) {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        guard !isPaused else { return }
        if let bundleID, disabledApplications.contains(bundleID) {
            return
        }
        if let types = pasteboard.types, types.contains(where: { Self.ignoredTypes.contains($0) }) {
            return
        }
        guard var text = pasteboard.string(forType: .string), !Self.isBlank(text) else { return }
        // 書き換えの正規表現もメインスレッドで走るので、その前に弾く
        guard ClipboardHistory.accepts(text) else { return }
        if let rewritten = rewriter.rewrite(text, bundleID: bundleID) {
            // string 以外の型は書き換え前の内容が残るので捨てる
            pasteboard.clearContents()
            pasteboard.setString(rewritten, forType: .string)
            // 自分の書き込みを次の tick で拾い直さない
            lastChangeCount = pasteboard.changeCount
            text = rewritten
        }
        guard !Self.isBlank(text) else { return }
        onCopy(text)
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
