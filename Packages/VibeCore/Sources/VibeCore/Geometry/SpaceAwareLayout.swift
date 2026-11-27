import Foundation

/// Builds a layout that includes windows on desktops that aren't showing,
/// each tagged with its desktop number.
/// What a Space-aware save needs besides the visible windows.
public struct SpaceContext: Sendable {
    public let spaces: SpaceSnapshot
    /// The layout saved last time, to borrow titles from.
    public let previous: Layout?

    public init(spaces: SpaceSnapshot, previous: Layout?) {
        self.spaces = spaces
        self.previous = previous
    }
}

public enum SpaceAwareLayout {
    /// How close (points per edge) an off-desktop window must be to a saved one to borrow its title.
    public static let titleMatchTolerance = 2.0

    public static func build(
        from snapshots: [WindowSnapshot],
        displays: [DisplayInfo],
        filter: LayoutFilter,
        capturedAt: Date,
        context: SpaceContext
    ) -> Layout {
        let spaces = context.spaces
        let visible = LayoutBuilder.build(from: snapshots, displays: displays, filter: filter, capturedAt: capturedAt)
            .windows
            .map { record in record.withSpaceIndex(currentIndex(for: record, displays: displays, spaces: spaces)) }
        let seen = Set(snapshots.compactMap(\.windowID))
        let offSpace = spaces.offSpaceWindows.filter { !seen.contains($0.windowID) }
        let hidden = records(for: offSpace, after: visible, displays: displays, filter: filter, spaces: spaces)
            .map { titled($0, previous: context.previous, displays: displays) }
        let all = (visible + hidden).sorted { ($0.bundleID, $0.indexInApp) < ($1.bundleID, $1.indexInApp) }
        return Layout(windows: all, capturedAt: capturedAt, displays: displays)
    }

    private static func currentIndex(for record: WindowRecord, displays: [DisplayInfo], spaces: SpaceSnapshot) -> Int? {
        displays.first { $0.key == record.displayKey }.flatMap(spaces.currentIndex(for:))
    }

    /// Records for off-desktop windows, numbered after each app's visible windows.
    private static func records(
        for windows: [OffSpaceWindow],
        after visible: [WindowRecord],
        displays: [DisplayInfo],
        filter: LayoutFilter,
        spaces: SpaceSnapshot
    ) -> [WindowRecord] {
        var nextIndex = Dictionary(visible.map { ($0.bundleID, $0.indexInApp + 1) }, uniquingKeysWith: max)
        return windows.compactMap { window in
            let index = nextIndex[window.bundleID, default: 0]
            let snapshot = WindowSnapshot(
                bundleID: window.bundleID, appPath: window.appPath, appName: window.appName, title: "",
                indexInApp: index, frame: window.frame, subrole: LayoutFilter.standardSubrole,
                isMinimized: false, isFullScreen: false, windowID: window.windowID
            )
            guard filter.accepts(snapshot),
                  let display = LayoutGeometry.display(for: window.frame, in: displays) else { return nil }
            nextIndex[window.bundleID] = index + 1
            return LayoutGeometry.record(for: snapshot, on: display).withSpaceIndex(spaces.index(of: window.spaceID))
        }
    }

    /// The window server gives no titles without Screen Recording, so reuse the title
    /// of the window saved last time at the same place, which keeps title matching working.
    private static func titled(_ record: WindowRecord, previous: Layout?, displays: [DisplayInfo]) -> WindowRecord {
        guard let display = displays.first(where: { $0.key == record.displayKey }) else { return record }
        let target = LayoutGeometry.absoluteFrame(for: record, on: display)
        let match = previous?.windows.first { old in
            guard old.bundleID == record.bundleID, old.displayKey == record.displayKey else { return false }
            let frame = LayoutGeometry.absoluteFrame(for: old, on: display)
            return abs(frame.x - target.x) <= titleMatchTolerance && abs(frame.y - target.y) <= titleMatchTolerance
                && abs(frame.width - target.width) <= titleMatchTolerance
                && abs(frame.height - target.height) <= titleMatchTolerance
        }
        return match.map { record.withTitle($0.title) } ?? record
    }
}
