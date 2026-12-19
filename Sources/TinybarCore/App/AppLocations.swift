import Foundation

/// 設定・データ・Keychain の置き場所。TINYBAR_TEST_ROOT があれば全部まとめてテスト用に差し替える。
/// 一部だけ本物を触る中途半端な隔離にならないよう、個別には切り替えられないようにしている
public struct AppLocations: Equatable, Sendable {
    public static let testRootVariable = "TINYBAR_TEST_ROOT"
    private static let productionKeychainService = "com.akiym.tinybar"
    private static let testKeychainService = "com.akiym.tinybar.test"

    public var configDirectory: URL
    public var dataDirectory: URL
    public var keychainService: String
    /// true のときはアラートや許可ダイアログを出さない。e2e で main スレッドが止まると応答できなくなるため
    public var isIsolated: Bool
    /// clipboard 履歴・ランチャー履歴の暗号化鍵を置く Keychain の service。`tinybar secret` の service と分けて CLI の ls / rm の対象にしない
    public var dataKeychainService: String { keychainService + ".data" }

    public static func resolve(environment: [String: String], homeDirectory: URL, applicationSupportDirectory: URL)
        -> AppLocations
    {
        if let root = environment[testRootVariable], !root.isEmpty {
            let rootURL = URL(fileURLWithPath: root, isDirectory: true)
            return AppLocations(
                configDirectory: rootURL.appending(path: "config"),
                dataDirectory: rootURL.appending(path: "data"),
                keychainService: testKeychainService,
                isIsolated: true
            )
        }
        return AppLocations(
            configDirectory: homeDirectory.appending(path: ".config/tinybar"),
            dataDirectory: applicationSupportDirectory.appending(path: "tinybar"),
            keychainService: productionKeychainService,
            isIsolated: false
        )
    }

    /// 隔離中にモーダルの代わりに stderr へ書く 1 行。e2e が行単位で探せるよう改行は畳む
    public static func alertLine(title: String, message: String) -> String {
        let folded = message.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: " ")
        return "alert: \(title): \(folded)"
    }
}
