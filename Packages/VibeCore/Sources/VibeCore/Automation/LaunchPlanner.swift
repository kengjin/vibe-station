import Foundation

/// An app to start because the layout has windows for it and it isn't running.
public struct AppToLaunch: Equatable, Sendable {
    public let bundleID: String
    public let appPath: String
    public let appName: String

    public init(bundleID: String, appPath: String, appName: String) {
        self.bundleID = bundleID
        self.appPath = appPath
        self.appName = appName
    }
}

/// Which apps were launched for a restore, by bundle ID.
public struct LaunchReport: Equatable, Sendable {
    public static let none = LaunchReport(launched: [], failed: [])

    public let launched: [String]
    public let failed: [String]

    public init(launched: [String], failed: [String]) {
        self.launched = launched
        self.failed = failed
    }
}

public enum LaunchPlanner {
    /// The apps to launch for these saved windows: one per bundle ID, in
    /// layout order. Skips excluded apps, Vibe Station itself, and any path
    /// that isn't a plain absolute `.app` bundle (the layout file is user data).
    public static func apps(toLaunch records: [WindowRecord], excluding excluded: Set<String>) -> [AppToLaunch] {
        var seen = Set<String>()
        return records.compactMap { record in
            guard !excluded.contains(record.bundleID),
                  record.bundleID != VibeCore.bundleID,
                  isValidAppPath(record.appPath),
                  seen.insert(record.bundleID).inserted
            else { return nil }
            return AppToLaunch(bundleID: record.bundleID, appPath: record.appPath, appName: record.appName)
        }
    }

    static func isValidAppPath(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return path.hasPrefix("/")
            && path.hasSuffix(".app")
            && !components.contains("..")
            && !components.contains(".")
    }
}
