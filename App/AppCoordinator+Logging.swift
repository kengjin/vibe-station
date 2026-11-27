import Foundation
import VibeCore

/// Save summaries and skip logging, kept out of the main coordinator file.
extension AppCoordinator {
    /// Logs every window that won't be saved and why, so a missing window can be explained
    /// with `log show --predicate 'subsystem == "dev.vibestation.VibeStation"'`.
    func logSkippedWindows(in snapshots: [WindowSnapshot]) {
        let skipped = snapshots.compactMap { snapshot in
            layoutFilter.skipReason(for: snapshot).map { (snapshot, $0) }
        }
        Self.log.notice("Read \(snapshots.count) windows, skipping \(skipped.count)")
        for (window, reason) in skipped {
            let detail = "\(window.appName) \(Int(window.frame.width))x\(Int(window.frame.height)): \(reason)"
            Self.log.notice("Skipped window \(detail, privacy: .public)")
        }
    }

    static func summary(for layout: Layout) -> String {
        let time = layout.capturedAt.formatted(date: .omitted, time: .shortened)
        return "Saved \(layout.windows.count) windows from \(layout.appCount) apps at \(time)"
    }
}
