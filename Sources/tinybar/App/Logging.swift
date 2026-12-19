import os

extension Logger {
    /// tinybar の subsystem に揃えた Logger
    init(category: String) {
        self.init(subsystem: "com.akiym.tinybar", category: category)
    }

    /// "<message>: <error>" を出す。既定の privacy では動的な値が <private> に伏せられ、ファイル名やエラーが読めなくなる。
    /// message は丸ごと public で出るので、clipboard の本文など伏せるべき値は埋めない
    func error(_ message: String, _ error: any Error) {
        self.error("\(message, privacy: .public): \(String(describing: error), privacy: .public)")
    }
}
