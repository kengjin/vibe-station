import Foundation

/// A short-lived handle on the live windows, used for one restore.
///
/// `windows` are read once when the session opens. `apply` moves the window
/// at each move's `liveIndex` and returns one outcome per move, in order.
/// Implementations block on Accessibility calls, so callers run them off the
/// main actor.
public protocol WindowRestoreSession: Sendable {
    var windows: [WindowSnapshot] { get }
    /// Bundle IDs of all running apps, including ones with no windows.
    var runningBundleIDs: Set<String> { get }
    func apply(_ moves: [WindowMove]) -> [MoveOutcome]
}

/// Opens restore sessions. Implemented with Accessibility in the app; tests use a fake.
public protocol WindowRestoring: Sendable {
    func openSession() throws(WindowReadError) -> any WindowRestoreSession
}
