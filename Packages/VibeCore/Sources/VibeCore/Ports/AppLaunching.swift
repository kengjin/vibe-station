/// Starts apps that a layout needs.
public protocol AppLaunching: Sendable {
    /// Launches each app in the background and waits (with a timeout) for it
    /// to open a window. Returns a report keyed by bundle ID. Never throws:
    /// a failed launch is reported, and the rest of the restore goes ahead.
    func launch(_ apps: [AppToLaunch]) async -> LaunchReport
}
