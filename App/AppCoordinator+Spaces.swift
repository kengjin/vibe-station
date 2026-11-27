import Foundation
import VibeCore

/// Windows saved on a desktop that wasn't showing when the layout was restored.
struct PendingSpaceRestore: Equatable {
    let locationID: UUID
    let generation: Int
    let records: [WindowRecord]
}

/// Experimental Spaces support.
///
/// macOS only lets apps see and move windows on the desktop that's showing,
/// and moving a window to another desktop has been blocked since macOS 14.5.
/// So: saves keep windows on other desktops (with their desktop number), a
/// restore moves what's visible, and the rest are put back when you switch to
/// their desktop. Nothing is ever moved between desktops.
extension AppCoordinator {
    /// A plain layout, or one that includes other desktops when Spaces support is on and readable.
    func buildLayout(from snapshots: [WindowSnapshot], previous: Layout?) -> Layout {
        let displays = tracker.currentDisplays
        if isSpacesEnabled, let spaces = spacesProvider.snapshot() {
            return SpaceAwareLayout.build(
                from: snapshots, displays: displays, filter: layoutFilter, capturedAt: now(),
                context: SpaceContext(spaces: spaces, previous: previous)
            )
        }
        return LayoutBuilder.build(from: snapshots, displays: displays, filter: layoutFilter, capturedAt: now())
    }

    func rememberWindowsOnOtherSpaces(_ records: [WindowRecord], location: UUID, generation: Int) {
        pendingSpaceRestore = records.isEmpty || !isSpacesEnabled
            ? nil
            : PendingSpaceRestore(locationID: location, generation: generation, records: records)
    }

    /// Called when the user switches desktop. Waits briefly for the switch to finish, then catches up.
    func activeSpaceChanged() {
        guard isSpacesEnabled, pendingSpaceRestore != nil else { return }
        pendingCatchUp?.cancel()
        let delay = catchUpDelay
        pendingCatchUp = Task { [weak self] in
            // Task.sleep only throws CancellationError: a newer switch replaced this one.
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.catchUpOnSpace()
        }
    }

    private func catchUpOnSpace() async {
        guard let pending = pendingSpaceRestore, isSpacesEnabled, isAccessibilityGranted, !isRestoring else { return }
        guard tracker.currentLocation?.id == pending.locationID, tracker.generation == pending.generation else {
            // The displays changed since that restore; its targets are stale.
            pendingSpaceRestore = nil
            return
        }
        isRestoring = true
        cancelAutoSave()
        defer { isRestoring = false }
        do {
            let layout = Layout(windows: pending.records, capturedAt: now())
            let report = try await runRestore(layout: layout, generation: pending.generation, launchApps: false)
            rememberWindowsOnOtherSpaces(report.plan.onOtherSpaces, location: pending.locationID,
                                         generation: pending.generation)
            let summary = report.summary
            if summary.moved + summary.alreadyInPlace > 0 {
                lastRestoreSummary = "This desktop: " + summary.text
            }
            Self.log.notice("Desktop catch-up: \(summary.text, privacy: .public)")
        } catch {
            Self.log.notice("Desktop catch-up stopped: \(String(describing: error), privacy: .public)")
        }
    }
}
