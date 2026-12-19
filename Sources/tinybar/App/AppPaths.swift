import Foundation
import TinybarCore

enum AppPaths {
    static let locations = AppLocations.resolve(
        environment: ProcessInfo.processInfo.environment,
        homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
        applicationSupportDirectory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    )
    static let configDirectory = locations.configDirectory
    static let configFile = configDirectory.appending(path: "config.toml")
    static let dataDirectory = locations.dataDirectory
    static let clipboard = DataFile(directory: dataDirectory, name: "clipboard")
    static let queryHistory = DataFile(directory: dataDirectory, name: "query_history")
    static let selectionHistory = DataFile(directory: dataDirectory, name: "selection_history")
    static let dataFiles = [clipboard, queryHistory, selectionHistory]
    static let controlSocket = dataDirectory.appending(path: "control.sock")

    static func prepare() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: configFile.path) {
            try ConfigLoader.defaultTOML.write(to: configFile, atomically: true, encoding: .utf8)
        }
    }

    static func readConfigText() throws -> String {
        try String(contentsOf: configFile, encoding: .utf8)
    }
}
