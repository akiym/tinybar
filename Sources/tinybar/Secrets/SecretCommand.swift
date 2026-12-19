import Foundation
import TinybarCore

/// `tinybar secret ...` の処理。NSApplication を作らずに終了する
enum SecretCommand {
    static let names = GitHubAccount.Kind.allCases.map(\.secretName)

    static let usage = """
        usage: tinybar secret set <name>   (reads the value from stdin)
               tinybar secret rm <name>
               tinybar secret ls
        names: \(names.joined(separator: ", "))
        """

    private struct UsageError: Error {
        let message: String
    }

    /// arguments は "secret" より後ろ。終了コードを返す
    static func run(_ arguments: [String]) -> Int32 {
        do {
            switch arguments.first {
            case "set":
                let name = try requireName(arguments)
                let value = readValue()
                guard !value.isEmpty else { throw UsageError(message: "secret value is empty") }
                if name == GitHubAccount.Kind.enterprise.secretName {
                    let credential = try enterpriseCredential(token: value)
                    try KeychainStore.shared.set(name, value: credential.stored)
                    StandardError.print("Saved \(name) to Keychain for \(credential.origin)")
                } else {
                    try KeychainStore.shared.set(name, value: value)
                    StandardError.print("Saved \(name) to Keychain")
                }
            case "rm":
                let name = try requireName(arguments)
                try KeychainStore.shared.delete(name)
                StandardError.print("Removed \(name) from Keychain")
            case "ls" where arguments.count == 1:
                for name in try KeychainStore.shared.list() {
                    print(name)
                }
            default:
                throw UsageError(message: usage)
            }
            return 0
        } catch let error as UsageError {
            StandardError.print(error.message)
            return 1
        } catch {
            StandardError.print("keychain error: \(error)")
            return 2
        }
    }

    private static func requireName(_ arguments: [String]) throws -> String {
        guard arguments.count == 2 else { throw UsageError(message: usage) }
        let name = arguments[1]
        guard names.contains(name) else {
            throw UsageError(message: "unknown secret name: \(name)\nnames: \(names.joined(separator: ", "))")
        }
        return name
    }

    /// GHE の token は、保存する時点の github.enterprise_api の宛先に縛る。以後その宛先にしか送らない
    private static func enterpriseCredential(token: String) throws -> EnterpriseCredential {
        let config: Config
        do {
            config = try ConfigLoader.load(toml: AppPaths.readConfigText(), homeDirectory: NSHomeDirectory())
        } catch {
            throw UsageError(message: "cannot read \(AppPaths.configFile.path): \(error)")
        }
        guard let api = config.github.enterpriseAPI, let credential = EnterpriseCredential(api: api, token: token)
        else {
            throw UsageError(
                message:
                    "set [github] enterprise_api in \(AppPaths.configFile.path) first; the token is saved for that host"
            )
        }
        return credential
    }

    // 値を引数で受けるとシェルの履歴や ps に残るので stdin から読む
    private static func readValue() -> String {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
