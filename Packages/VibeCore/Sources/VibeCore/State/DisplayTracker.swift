import Foundation

/// Inputs to the display state machine. The OS adapter turns CoreGraphics
/// reconfiguration callbacks into these; the coordinator sends `settled`
/// when the debounce timer fires.
public enum DisplayEvent: Equatable, Sendable {
    /// `kCGDisplayBeginConfigurationFlag`: displays are about to change.
    case reconfigurationBegan
    /// Any other reconfiguration callback (added, removed, moved, mode changed…).
    case reconfigurationEnded
    /// The debounce timer fired; these are the displays connected now.
    case settled([DisplayInfo])
    /// The saved locations changed (named, renamed, deleted, imported).
    case locationsUpdated([Location])
    /// The screen locked. macOS hides app windows from Accessibility until unlock.
    case sessionLocked
    /// The screen unlocked.
    case sessionUnlocked
}

/// Side effects the coordinator must carry out.
public enum DisplayEffect: Equatable, Sendable {
    /// Cancel any pending settle timer and start a new one.
    case scheduleSettle(after: Duration)
    /// Displays settled on a saved location (used for restore from Phase 3).
    case locationEntered(Location)
    /// Displays settled on a set that no saved location matches.
    case unknownLocationDetected(LocationFingerprint)
    /// Displays came back to a saved location that has a layout: restore it.
    /// Not sent for the first settle after launch, so starting the app never moves windows.
    /// `launchApps` is false when it's the same location as before (wake, a display blip),
    /// so apps you quit there aren't started again.
    case restoreRequested(Location, launchApps: Bool)
}

/// Where the current displays resolved to once they settled.
public enum LocationStatus: Equatable, Sendable {
    case known(Location, displays: [DisplayInfo])
    case unknown(LocationFingerprint, displays: [DisplayInfo])

    var location: Location? {
        if case let .known(location, _) = self {
            return location
        }
        return nil
    }

    var displays: [DisplayInfo] {
        switch self {
        case let .known(_, displays), let .unknown(_, displays): displays
        }
    }
}

public enum DisplayPhase: Equatable, Sendable {
    /// Just launched; waiting for the first settle.
    case starting
    /// Displays are changing. Auto-save is frozen.
    case reconfiguring
    /// Displays are settled. Auto-save may run.
    case stable(LocationStatus)
}

/// Pure state machine for display changes.
///
/// The key rule: the moment macOS signals a change is *beginning*, auto-save
/// freezes, before macOS piles windows onto the remaining screen. It only
/// thaws once the displays have been quiet for `settleDelay`.
public struct DisplayTracker: Equatable, Sendable {
    public static let defaultSettleDelay: Duration = .milliseconds(1500)

    public let phase: DisplayPhase
    public let locations: [Location]
    public let settleDelay: Duration
    /// Bumped on every reconfiguration event. Work started in one generation
    /// (an auto-save read, a restore) is discarded if it finishes in another,
    /// even when the displays end up back where they were.
    public let generation: Int
    /// The saved location the displays last settled on (nil for an unnamed set).
    /// Kept while reconfiguring, to tell a return to the same place from an arrival.
    public let lastLocationID: UUID?
    /// True while the screen is locked. Auto-save is frozen, and a settle after a
    /// display change waits for unlock, since a restore can't see any windows yet.
    public let isSessionLocked: Bool

    private init(
        phase: DisplayPhase,
        locations: [Location],
        settleDelay: Duration,
        generation: Int,
        lastLocationID: UUID? = nil,
        isSessionLocked: Bool = false
    ) {
        self.phase = phase
        self.locations = locations
        self.settleDelay = settleDelay
        self.generation = generation
        self.lastLocationID = lastLocationID
        self.isSessionLocked = isSessionLocked
    }

    public static func initial(
        locations: [Location],
        settleDelay: Duration = defaultSettleDelay
    ) -> DisplayTracker {
        DisplayTracker(phase: .starting, locations: locations, settleDelay: settleDelay, generation: 0)
    }

    public var isAutoSaveAllowed: Bool {
        if case .stable = phase {
            return !isSessionLocked
        }
        return false
    }

    /// True once the displays have settled, whatever the lock state. Window shortcuts
    /// only need stable screens: a key press means someone is at an unlocked Mac.
    public var isDisplayStable: Bool {
        if case .stable = phase {
            return true
        }
        return false
    }

    public var currentLocation: Location? {
        if case let .stable(status) = phase {
            return status.location
        }
        return nil
    }

    public var currentDisplays: [DisplayInfo] {
        if case let .stable(status) = phase {
            return status.displays
        }
        return []
    }

    public var menuStatus: MenuBarStatus {
        guard case let .stable(status) = phase else { return .detecting }
        switch status {
        case let .known(location, _): return .known(name: location.name)
        case let .unknown(fingerprint, _): return .newLocation(displayCount: fingerprint.displayCount)
        }
    }

    /// Returns the next state and the effects to perform. Never mutates `self`.
    public func handle(_ event: DisplayEvent) -> (DisplayTracker, [DisplayEffect]) {
        switch event {
        case .reconfigurationBegan, .reconfigurationEnded:
            (with(phase: .reconfiguring, generation: generation + 1), [.scheduleSettle(after: settleDelay)])
        case let .settled(displays):
            settle(on: displays)
        case let .locationsUpdated(newLocations):
            (relabel(with: newLocations), [])
        case .sessionLocked:
            (with(locked: true), [])
        case .sessionUnlocked:
            unlock()
        }
    }

    /// Releases a settle held while locked. A plain lock and unlock with no display
    /// change leaves the state alone, so it never moves windows.
    private func unlock() -> (DisplayTracker, [DisplayEffect]) {
        let unlocked = with(locked: false)
        guard isSessionLocked, phase == .reconfiguring else { return (unlocked, []) }
        return (unlocked, [.scheduleSettle(after: settleDelay)])
    }

    private func settle(on displays: [DisplayInfo]) -> (DisplayTracker, [DisplayEffect]) {
        guard !displays.isEmpty else {
            // Everything asleep or mid-switch: stay frozen and look again later.
            return (with(phase: .reconfiguring), [.scheduleSettle(after: settleDelay)])
        }
        if isSessionLocked, phase == .reconfiguring {
            // Windows are hidden behind the lock screen; unlocking schedules the settle again.
            return (self, [])
        }
        let status = Self.resolve(displays, in: locations)
        let next = DisplayTracker(
            phase: .stable(status), locations: locations, settleDelay: settleDelay, generation: generation,
            lastLocationID: status.location?.id, isSessionLocked: isSessionLocked
        )
        if case let .stable(previous) = phase, Self.sameLocation(previous, status) {
            // A stray settle with nothing changed: keep the state, no effects.
            return (self, [])
        }
        switch status {
        case let .known(location, _):
            guard phase == .reconfiguring, location.preferredLayout != nil else {
                return (next, [.locationEntered(location)])
            }
            let arrived = lastLocationID != location.id
            return (next, [.locationEntered(location), .restoreRequested(location, launchApps: arrived)])
        case let .unknown(fingerprint, _):
            return (next, [.unknownLocationDetected(fingerprint)])
        }
    }

    /// New locations list; if stable, re-resolve the label without re-entering.
    private func relabel(with newLocations: [Location]) -> DisplayTracker {
        guard case let .stable(status) = phase else {
            return DisplayTracker(
                phase: phase, locations: newLocations, settleDelay: settleDelay, generation: generation,
                lastLocationID: lastLocationID, isSessionLocked: isSessionLocked
            )
        }
        let updated = Self.resolve(status.displays, in: newLocations)
        return DisplayTracker(
            phase: .stable(updated), locations: newLocations, settleDelay: settleDelay, generation: generation,
            lastLocationID: updated.location?.id, isSessionLocked: isSessionLocked
        )
    }

    private func with(phase newPhase: DisplayPhase, generation newGeneration: Int? = nil) -> DisplayTracker {
        DisplayTracker(
            phase: newPhase, locations: locations, settleDelay: settleDelay, generation: newGeneration ?? generation,
            lastLocationID: lastLocationID, isSessionLocked: isSessionLocked
        )
    }

    private func with(locked: Bool) -> DisplayTracker {
        DisplayTracker(
            phase: phase, locations: locations, settleDelay: settleDelay, generation: generation,
            lastLocationID: lastLocationID, isSessionLocked: locked
        )
    }

    private static func resolve(_ displays: [DisplayInfo], in locations: [Location]) -> LocationStatus {
        let fingerprint = LocationFingerprint(displays: displays)
        if let location = LocationMatcher.match(fingerprint, in: locations) {
            return .known(location, displays: displays)
        }
        return .unknown(fingerprint, displays: displays)
    }

    private static func sameLocation(_ lhs: LocationStatus, _ rhs: LocationStatus) -> Bool {
        switch (lhs, rhs) {
        case let (.known(left, _), .known(right, _)): left.id == right.id
        case let (.unknown(left, _), .unknown(right, _)): left == right
        default: false
        }
    }
}
