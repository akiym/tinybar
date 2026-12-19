import Foundation

/// エディタは atomic rename で保存するためディレクトリを監視するが、
/// 上書き保存やシンボリックリンク経由ではディレクトリにイベントが出ないので、ファイル自身も監視する
@MainActor
final class ConfigWatcher {
    private let directory: URL
    private let file: URL
    private let onChange: @MainActor () -> Void
    private var directorySource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    // 保存直後はイベントが複数回来るので 300ms まとめる
    private let debouncer = Debouncer(delay: .milliseconds(300))

    init(directory: URL, file: URL, onChange: @escaping @MainActor () -> Void) {
        self.directory = directory
        self.file = file
        self.onChange = onChange
    }

    func start() {
        stop()
        directorySource = makeSource(path: directory.path) { [weak self] in self?.fileDidChange() }
        watchFile()
    }

    func stop() {
        directorySource?.cancel()
        directorySource = nil
        fileSource?.cancel()
        fileSource = nil
        debouncer.cancel()
    }

    // rename で置き換わった後は古い vnode を見続けてしまうので、イベントのたびに開き直す
    private func watchFile() {
        fileSource?.cancel()
        fileSource = makeSource(path: file.path) { [weak self] in self?.fileDidChange() }
    }

    private func fileDidChange() {
        watchFile()
        debouncer.schedule { [weak self] in self?.onChange() }
    }

    private func makeSource(path: String, handler: @escaping @MainActor () -> Void) -> DispatchSourceFileSystemObject? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .rename, .delete, .attrib],
            queue: .main
        )
        source.setEventHandler {
            MainActor.assumeIsolated { handler() }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        source.resume()
        return source
    }
}
