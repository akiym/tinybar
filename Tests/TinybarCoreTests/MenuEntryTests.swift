import Foundation
import Testing

@testable import TinybarCore

@Suite struct MenuEntryTests {
    @Test func itemDefaultsAreNil() {
        let item = MenuItem(title: "o/r")
        #expect(item.color == nil)
        #expect(item.symbol == nil)
        #expect(item.action == nil)
        #expect(item.alternate == nil)
    }

    @Test func alternateIsEquatable() {
        let account = GitHubAccount.github(token: "t")
        let alternate = MenuItem.Alternate(
            title: "Mark all 2 in o/r as read", action: .markRepositoryRead(account: account, repository: "o/r"))
        let a = MenuEntry.item(MenuItem(title: "o/r", alternate: alternate))
        let b = MenuEntry.item(MenuItem(title: "o/r", alternate: alternate))
        #expect(a == b)
        #expect(a != .separator)
    }
}
