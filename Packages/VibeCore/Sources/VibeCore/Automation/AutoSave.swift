import Foundation

/// Permission to auto-save, taken when the save starts and checked again
/// before anything is written.
///
/// Reading windows takes time. If the displays start changing meanwhile,
/// macOS may already be piling windows onto the remaining screen, and that
/// read must not overwrite the good layout. Any reconfiguration event bumps
/// the tracker's generation, which voids every ticket issued before it.
public struct AutoSaveTicket: Equatable, Sendable {
    public let locationID: UUID
    public let generation: Int

    /// Nil unless the displays are stable on a saved location.
    public init?(tracker: DisplayTracker) {
        guard tracker.isAutoSaveAllowed, let location = tracker.currentLocation else { return nil }
        locationID = location.id
        generation = tracker.generation
    }

    public func isValid(in tracker: DisplayTracker) -> Bool {
        tracker.isAutoSaveAllowed && tracker.generation == generation && tracker.currentLocation?.id == locationID
    }
}

public enum AutoSavePolicy {
    /// Wait this long after the last window change before saving.
    public static let debounce: Duration = .seconds(2)

    /// The layout to store, or nil when there's nothing worth writing:
    /// - an empty read (screen locked, apps still launching, a transient AX
    ///   failure) never replaces a layout;
    /// - the same windows as last time aren't rewritten, so the file isn't
    ///   touched on every focus change.
    public static func layoutToWrite(_ new: Layout, replacing existing: Layout?) -> Layout? {
        guard !new.windows.isEmpty else { return nil }
        guard let existing else { return new }
        return existing.windows == new.windows ? nil : new
    }

    /// True if the displays connected right now are still the location's.
    /// A last check against the OS, in case a display change hasn't reached
    /// the tracker yet.
    public static func displaysMatch(_ location: Location, live displays: [DisplayInfo]) -> Bool {
        LocationMatcher.match(LocationFingerprint(displays: displays), in: [location]) != nil
    }
}
