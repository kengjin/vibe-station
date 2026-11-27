import Foundation

/// Works out which live windows to move where, without touching any of them.
public enum RestorePlanner {
    /// A window within this many points of its target on every edge counts as in place.
    public static let inPlaceTolerance = 1.0

    public static func plan(
        layout: Layout,
        live: [WindowSnapshot],
        runningBundleIDs: Set<String>,
        displays: [DisplayInfo],
        filter: LayoutFilter,
        spaces: SpaceSnapshot? = nil
    ) -> RestorePlan {
        let mapping = DisplayMapper.map(saved: layout.displays ?? [], to: displays)
        // A display that isn't connected (shouldn't happen for the same location) falls back to the first one.
        let resolve: (WindowRecord) -> DisplayInfo? = { mapping[$0.displayKey] ?? displays.first }
        // Damaged records (bad frame, no bundle ID) are reported, never sent to Accessibility.
        let (restorable, damaged) = partition(layout.windows, by: \.isRestorable)
        var invalid = damaged
        // Excluded apps are left alone entirely: not moved, launched, or reported missing.
        let candidates = restorable.filter { !filter.excludedBundleIDs.contains($0.bundleID) }
        // Windows saved on a desktop that isn't showing wait, so they can't grab a visible window.
        let (included, onOtherSpaces) = partition(candidates) {
            isOnShowingSpace($0, display: resolve($0), spaces: spaces)
        }
        let (runningRecords, notRunning) = partition(included) { runningBundleIDs.contains($0.bundleID) }
        // Only standard windows may be moved; keep original indexes so moves point into `live`.
        let movable = live.indices.filter { filter.accepts(live[$0]) }
        let result = WindowMatcher.match(records: runningRecords, live: movable.map { live[$0] })
        var moves: [WindowMove] = []
        var alreadyInPlace = 0
        for match in result.matches {
            let liveIndex = movable[match.liveIndex]
            let display = resolve(match.record)
            if let move = move(for: match.record, live: live[liveIndex], liveIndex: liveIndex, display: display) {
                // Last line of defence: whatever the input, only sane frames are moved to.
                if move.target.isPlausibleFrame {
                    moves.append(move)
                } else {
                    invalid.append(match.record)
                }
            } else {
                alreadyInPlace += 1
            }
        }
        return RestorePlan(
            moves: moves,
            alreadyInPlace: alreadyInPlace,
            appNotRunning: notRunning,
            windowNotFound: result.unmatched,
            onOtherSpaces: onOtherSpaces,
            invalid: invalid
        )
    }

    /// True unless Spaces support is on and the record's desktop isn't the one its display shows.
    private static func isOnShowingSpace(
        _ record: WindowRecord,
        display: DisplayInfo?,
        spaces: SpaceSnapshot?
    ) -> Bool {
        guard let spaces, let saved = record.spaceIndex, let display,
              let showing = spaces.currentIndex(for: display) else { return true }
        return saved == showing
    }

    /// The move needed, or nil if the window is already where (and how) it was saved.
    private static func move(
        for record: WindowRecord,
        live: WindowSnapshot,
        liveIndex: Int,
        display: DisplayInfo?
    ) -> WindowMove? {
        let minimize: Bool? = record.isMinimized == live.isMinimized ? nil : record.isMinimized
        if record.isMinimized, live.isMinimized {
            return nil
        }
        guard let display else { return nil }
        let target = LayoutGeometry.absoluteFrame(for: record, on: display)
        if minimize == nil, isClose(live.frame, target) {
            return nil
        }
        return WindowMove(liveIndex: liveIndex, target: target, minimize: minimize)
    }

    private static func isClose(_ lhs: Rect, _ rhs: Rect) -> Bool {
        abs(lhs.x - rhs.x) <= inPlaceTolerance
            && abs(lhs.y - rhs.y) <= inPlaceTolerance
            && abs(lhs.width - rhs.width) <= inPlaceTolerance
            && abs(lhs.height - rhs.height) <= inPlaceTolerance
    }

    private static func partition(
        _ records: [WindowRecord],
        by predicate: (WindowRecord) -> Bool
    ) -> ([WindowRecord], [WindowRecord]) {
        (records.filter(predicate), records.filter { !predicate($0) })
    }
}
