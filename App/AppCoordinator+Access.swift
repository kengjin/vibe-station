import Foundation
import VibeCore

/// What the menu shows, Accessibility state, the lock-state check and the window-action gate.
extension AppCoordinator {
    var menuStatus: MenuBarStatus {
        tracker.menuStatus
    }

    var currentDisplays: [DisplayInfo] {
        tracker.currentDisplays
    }

    var currentPreferredLayout: Layout? {
        tracker.currentLocation?.preferredLayout
    }

    var currentLocationName: String? {
        tracker.currentLocation?.name
    }

    /// What the system says about the permission right now, whatever the app last saw.
    var isAccessibilityTrustedNow: Bool {
        accessibility.isGranted
    }

    func requestAccessibility() {
        accessibility.request()
    }

    /// Window shortcuts run only on stable displays and never during a restore.
    /// The lock state is ignored: if it is ever stale, shortcuts must keep working.
    var canRunWindowActions: Bool {
        isAccessibilityGranted && tracker.isDisplayStable && !isRestoring
    }

    /// Why window actions can't run right now, for the diagnostic log.
    var windowActionBlocker: String {
        if !isAccessibilityGranted {
            return "no Accessibility access"
        }
        if isRestoring {
            return "a restore is running"
        }
        if !tracker.isDisplayStable {
            return "displays not settled (\(tracker.logDescription))"
        }
        return "nothing"
    }

    /// Clears a lock the OS no longer reports, for when the unlock notification was missed.
    /// Otherwise auto-save, and a restore held for unlock, would stay frozen until the next lock.
    func reconcileSessionLock() {
        guard tracker.isSessionLocked, !isScreenLocked() else { return }
        Self.log.notice("Screen is unlocked but no unlock event arrived; resuming")
        send(.sessionUnlocked)
    }
}
