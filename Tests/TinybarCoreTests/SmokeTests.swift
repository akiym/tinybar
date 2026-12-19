import Testing

@testable import TinybarCore

@Suite struct SmokeTests {
    @Test func versionIsSemver() {
        #expect(Tinybar.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil)
    }
}
