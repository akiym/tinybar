import AppKit
import TinybarCore

let usage = """
    usage: tinybar                  start the app
           tinybar reload           reload config in the running app
           tinybar accessibility    show whether Accessibility is granted (exit 1 if not)
           tinybar secret ...       manage Keychain secrets
    """

let arguments = CommandLine.arguments
if arguments.count > 1 {
    if arguments[1] == "secret" {
        exit(SecretCommand.run(Array(arguments.dropFirst(2))))
    }
    if arguments.count == 2, let request = ControlRequest(rawValue: arguments[1]) {
        exit(ControlClient.run(request, socketPath: AppPaths.controlSocket.path))
    }
    StandardError.print(usage)
    exit(1)
}

// システム設定が「スクロールバーを常に表示」でも、tinybar だけは overlay 式にする。
// AppKit は NSScroller.preferredScrollerStyle をこの default から決めるので、
// アプリのドメインに書けばグローバルドメインの設定より優先される。
// NSScroller がクラス初期化時に読むため NSApplication を作る前に設定する
UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
