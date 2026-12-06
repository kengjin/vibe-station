import Foundation
import os
import VibeCore

/// Logs to the unified system log and, from info level up, to a diagnostic file the user
/// can export (menu: Export Diagnostics…). Messages are plain strings, so never put
/// window titles or other content the user hasn't chosen to share into them.
struct AppLog: Sendable {
    static let subsystem = VibeCore.bundleID
    static let fileName = "VibeStation.log"

    /// The diagnostic file: `~/Library/Logs/VibeStation/VibeStation.log`, or a temporary
    /// folder when the app is only hosting tests.
    static let file: DiagnosticLogFile = {
        let failures = Logger(subsystem: subsystem, category: "DiagnosticLog")
        return DiagnosticLogFile(url: fileURL) { message in
            failures.error("\(message, privacy: .public)")
        }
    }()

    private static var fileURL: URL {
        let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let base = isTestHost
            ? FileManager.default.temporaryDirectory.appendingPathComponent("VibeStationTestLogs-\(getpid())")
            : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/VibeStation")
        return base.appendingPathComponent(fileName)
    }

    let category: String
    private let logger: Logger

    init(category: String) {
        self.category = category
        logger = Logger(subsystem: Self.subsystem, category: category)
    }

    /// System log only: too chatty for the file.
    func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }

    func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        record(.info, message)
    }

    func notice(_ message: String) {
        logger.notice("\(message, privacy: .public)")
        record(.notice, message)
    }

    func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        record(.error, message)
    }

    private func record(_ level: DiagnosticLogLevel, _ message: String) {
        let redacted = message.replacingOccurrences(of: Self.homePath, with: "~")
        Self.file.append(DiagnosticLogLine.format(date: Date(), level: level, category: category, message: redacted))
    }

    /// Replaced by `~` in the file, so an exported report doesn't carry the account name.
    private static let homePath = FileManager.default.homeDirectoryForCurrentUser.path
}
