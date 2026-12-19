import Foundation
import Testing

@testable import TinybarCore

@Suite struct AppLocationsTests {
    let home = URL(fileURLWithPath: "/Users/test")
    let support = URL(fileURLWithPath: "/Users/test/Library/Application Support")

    @Test func defaultLocations() {
        let locations = AppLocations.resolve(
            environment: [:], homeDirectory: home, applicationSupportDirectory: support)
        #expect(locations.configDirectory.path == "/Users/test/.config/tinybar")
        #expect(locations.dataDirectory.path == "/Users/test/Library/Application Support/tinybar")
        #expect(locations.keychainService == "com.akiym.tinybar")
        #expect(locations.dataKeychainService == "com.akiym.tinybar.data")
        #expect(!locations.isIsolated)
    }

    @Test func testRootIsolatesEverything() {
        let locations = AppLocations.resolve(
            environment: ["TINYBAR_TEST_ROOT": "/tmp/tb-1"],
            homeDirectory: home,
            applicationSupportDirectory: support
        )
        #expect(locations.configDirectory.path == "/tmp/tb-1/config")
        #expect(locations.dataDirectory.path == "/tmp/tb-1/data")
        #expect(locations.keychainService == "com.akiym.tinybar.test")
        #expect(locations.dataKeychainService == "com.akiym.tinybar.test.data")
        #expect(locations.isIsolated)
    }

    @Test func emptyTestRootIsIgnored() {
        let locations = AppLocations.resolve(
            environment: ["TINYBAR_TEST_ROOT": ""],
            homeDirectory: home,
            applicationSupportDirectory: support
        )
        #expect(
            locations
                == AppLocations.resolve(environment: [:], homeDirectory: home, applicationSupportDirectory: support))
    }

    @Test func alertLineFoldsNewlines() {
        #expect(
            AppLocations.alertLine(title: "Failed to load config", message: "a\nb\r\nc")
                == "alert: Failed to load config: a b c")
        #expect(AppLocations.alertLine(title: "T", message: "") == "alert: T: ")
    }
}
