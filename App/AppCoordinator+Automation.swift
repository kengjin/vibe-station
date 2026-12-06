import Foundation
import VibeCore

/// Auto-save and auto-restore.
///
/// Auto-save writes the location's `layout` (never the pinned one) 2 s after
/// the last window change, and only while the displays are stable. Every
/// reconfiguration event cancels a pending save and voids one in flight, so
/// the pile-up macOS makes when a monitor is unplugged is never saved.
///
/// Auto-restore runs when the displays settle back on a saved location
/// (not at app launch), launching missing apps first.
extension AppCoordinator {
    /// Called by the window observer on any window move, resize, open, close,
    /// minimise, or app launch/quit. Cheap: it only restarts the debounce timer.
    func windowsChanged() {
        reconcileSessionLock()
        if !isAccessibilityGranted {
            refreshAccessibility()
        }
        guard isAutoSaveEnabled, isAccessibilityGranted, !isRestoring,
              AutoSaveTicket(tracker: tracker) != nil else { return }
        pendingAutoSave?.cancel()
        let delay = autoSaveDelay
        pendingAutoSave = Task { [weak self] in
            // Task.sleep only throws CancellationError, which means a newer change replaced this one.
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.autoSave()
        }
    }

    func cancelAutoSave() {
        pendingAutoSave?.cancel()
        pendingAutoSave = nil
    }

    /// Restores after a reconnect or wake. Queued behind any restore still running, which
    /// will itself have been abandoned because the displays changed under it.
    func scheduleAutoRestore(launchApps: Bool) {
        refreshAccessibility()
        guard isAccessibilityGranted else {
            Self.log.notice("Auto-restore skipped: no Accessibility access")
            return
        }
        cancelAutoSave()
        let previous = pendingAutoRestore
        pendingAutoRestore = Task { [weak self] in
            await previous?.value
            await self?.autoRestore(launchApps: launchApps)
        }
    }

    private func autoRestore(launchApps: Bool, attempt: Int = 1) async {
        let generation = tracker.generation
        do {
            try await restoreLayout(launchApps: launchApps, waitIfBusy: true)
        } catch .locationChanged {
            Self.log.notice("Auto-restore stopped: displays changed again")
        } catch .noSavedLayout {
            Self.log.notice("Auto-restore skipped: no saved layout")
        } catch {
            guard attempt <= Self.autoRestoreRetries, isTransientRestoreFailure(error) else {
                Self.log.error("Auto-restore failed: \(String(describing: error))")
                return
            }
            // Just after wake or unlock, apps can refuse Accessibility calls for a moment.
            Self.log.notice("Auto-restore couldn't read windows (\(String(describing: error))); retrying")
            // Back off: apps can keep refusing calls for several seconds after wake.
            try? await Task.sleep(for: autoRestoreRetryDelay * attempt)
            guard !Task.isCancelled, tracker.generation == generation else { return }
            await autoRestore(launchApps: launchApps, attempt: attempt + 1)
        }
    }

    /// How many times an auto-restore is tried again after a transient read failure.
    static let autoRestoreRetries = 2

    /// A read failure while access is still granted: worth another try.
    private func isTransientRestoreFailure(_ error: CoordinatorError) -> Bool {
        switch error {
        case .windowReadFailed: true
        case .accessibilityNeeded: isAccessibilityGranted
        default: false
        }
    }

    private func autoSave() async {
        guard isAutoSaveEnabled, isAccessibilityGranted, !isRestoring,
              let ticket = AutoSaveTicket(tracker: tracker) else { return }
        let snapshots: [WindowSnapshot]
        do {
            snapshots = try await readWindows()
        } catch {
            Self.log.error("Auto-save read failed: \(String(describing: error))")
            return
        }
        // Every read is a burst of allocations, whether or not anything is written.
        defer { MemoryRelief.releaseFreePages() }
        guard isAutoSaveEnabled, ticket.isValid(in: tracker), !isRestoring, let location = tracker.currentLocation,
              AutoSavePolicy.displaysMatch(location, live: displayProvider.currentDisplays())
        else {
            Self.log.notice("Auto-save discarded: displays changed or a restore started during the read")
            return
        }
        let layout = buildLayout(from: snapshots, previous: location.preferredLayout)
        guard let toWrite = AutoSavePolicy.layoutToWrite(layout, replacing: location.layout) else { return }
        let updated = tracker.locations.map { $0.id == location.id ? $0.withLayout(toWrite) : $0 }
        do {
            try persist(updated)
        } catch {
            reportAutoSaveFailure()
            return
        }
        send(.locationsUpdated(updated))
        Self.log.info("Auto-saved \(toWrite.windows.count) windows")
    }
}
