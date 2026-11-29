import Foundation

/// The version shown in the menu, read from Info.plist so it always matches
/// `MARKETING_VERSION` in project.yml.
enum AppVersion {
    static let unknown = "unknown"
    private static let key = "CFBundleShortVersionString"

    static var current: String {
        shortVersion(from: Bundle.main.infoDictionary)
    }

    /// The short version in `info`, or `unknown` when it's missing, blank or not a string.
    static func shortVersion(from info: [String: Any]?) -> String {
        guard let version = info?[key] as? String,
              !version.trimmingCharacters(in: .whitespaces).isEmpty
        else { return unknown }
        return version
    }
}
