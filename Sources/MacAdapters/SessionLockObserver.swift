import AppKit
import CoreGraphics
import VibeCore

/// Reports screen lock and unlock as `DisplayEvent`s. Switching to another user
/// counts as a lock: this user's windows are hidden either way.
@MainActor
final class SessionLockObserver {
    private nonisolated static let log = AppLog(category: "SessionLock")
    private static let lockedKey = "CGSSessionScreenIsLocked"
    private static let lockNames = [Notification.Name("com.apple.screenIsLocked")]
    private static let unlockNames = [Notification.Name("com.apple.screenIsUnlocked")]

    private let onEvent: @MainActor (DisplayEvent) -> Void
    private var distributedTokens: [any NSObjectProtocol] = []
    private var workspaceTokens: [any NSObjectProtocol] = []

    init(onEvent: @escaping @MainActor (DisplayEvent) -> Void) {
        self.onEvent = onEvent
    }

    /// Starts listening and reports a lock at once if the screen is already locked.
    /// Safe to call twice.
    func start() {
        guard distributedTokens.isEmpty else { return }
        let distributed = DistributedNotificationCenter.default()
        distributedTokens = Self.lockNames.map { observe($0, on: distributed, sending: .sessionLocked) }
            + Self.unlockNames.map { observe($0, on: distributed, sending: .sessionUnlocked) }
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceTokens = [
            observe(NSWorkspace.sessionDidResignActiveNotification, on: workspace, sending: .sessionLocked),
            observe(NSWorkspace.sessionDidBecomeActiveNotification, on: workspace, sending: .sessionUnlocked),
        ]
        if Self.isScreenLocked() {
            onEvent(.sessionLocked)
        }
    }

    /// Safe to call twice.
    func stop() {
        distributedTokens.forEach(DistributedNotificationCenter.default().removeObserver)
        workspaceTokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        distributedTokens = []
        workspaceTokens = []
    }

    isolated deinit {
        stop()
    }

    private func observe(
        _ name: Notification.Name,
        on center: NotificationCenter,
        sending event: DisplayEvent
    ) -> any NSObjectProtocol {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Self.log.notice("System notification: \(name.rawValue)")
            MainActor.assumeIsolated { self?.onEvent(event) }
        }
    }

    /// Whether the screen is locked right now, as the window server reports it.
    static func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session[lockedKey] as? Bool) ?? false
    }
}
