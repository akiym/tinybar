import Foundation
import Testing

@testable import tinybar

@Suite(.timeLimit(.minutes(1))) struct KeychainStoreTests {
    // 同期テストは既定でメインアクター上で走る。SecItem がロック解除待ちなどで返らないと他の @MainActor テストまで止まるので、async にしてメインから外す
    @Test func setGetUpdateListDelete() async throws {
        // 本物の service(com.akiym.tinybar)を汚さないよう、毎回別の service 名を使う
        let store = KeychainStore(service: "com.akiym.tinybar.tests.\(UUID().uuidString)")
        defer {
            for name in (try? store.list()) ?? [] { try? store.delete(name) }
        }
        #expect(try store.get("github_token") == nil)
        try store.set("github_token", value: "first")
        #expect(try store.get("github_token") == "first")
        try store.set("github_token", value: "second")
        #expect(try store.get("github_token") == "second")
        try store.set("github_enterprise_token", value: "ghe")
        #expect(try store.list() == ["github_enterprise_token", "github_token"])
        try store.delete("github_token")
        #expect(try store.get("github_token") == nil)
        try store.delete("github_token")
        #expect(try store.list() == ["github_enterprise_token"])
    }
}
