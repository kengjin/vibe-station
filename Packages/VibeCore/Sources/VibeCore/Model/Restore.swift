import Foundation

/// One window to move. `liveIndex` points into the live snapshots the plan was made from.
public struct WindowMove: Equatable, Sendable {
    public let liveIndex: Int
    public let target: Rect
    /// Nil leaves the minimised state alone; otherwise set it to this value.
    public let minimize: Bool?

    public init(liveIndex: Int, target: Rect, minimize: Bool?) {
        self.liveIndex = liveIndex
        self.target = target
        self.minimize = minimize
    }
}

/// What a restore will do, worked out before touching any window.
public struct RestorePlan: Equatable, Sendable {
    public let moves: [WindowMove]
    /// Matched windows that are already where they belong.
    public let alreadyInPlace: Int
    /// Saved windows whose app isn't running.
    public let appNotRunning: [WindowRecord]
    /// Saved windows whose app is running but has no window left to match.
    public let windowNotFound: [WindowRecord]
    /// Saved windows on a desktop that isn't showing. Restored when you switch to it.
    public let onOtherSpaces: [WindowRecord]
    /// Saved windows skipped because their record is damaged (see `WindowRecord.isRestorable`).
    public let invalid: [WindowRecord]

    public init(
        moves: [WindowMove],
        alreadyInPlace: Int,
        appNotRunning: [WindowRecord],
        windowNotFound: [WindowRecord],
        onOtherSpaces: [WindowRecord] = [],
        invalid: [WindowRecord] = []
    ) {
        self.moves = moves
        self.alreadyInPlace = alreadyInPlace
        self.appNotRunning = appNotRunning
        self.windowNotFound = windowNotFound
        self.onOtherSpaces = onOtherSpaces
        self.invalid = invalid
    }
}

/// The outcome of applying one move.
public enum MoveOutcome: Equatable, Sendable {
    case moved
    /// The window ended up somewhere else (app refused or clamped it).
    case mismatch(actual: Rect)
    /// The window went away or rejected the change.
    case failed(String)
}

/// Counts shown in the menu after a restore.
public struct RestoreSummary: Equatable, Sendable {
    public let moved: Int
    public let alreadyInPlace: Int
    public let failed: Int
    public let appsNotRunning: Int
    public let windowsNotFound: Int
    public let appsLaunched: Int
    public let appsFailedToLaunch: Int
    public let windowsOnOtherSpaces: Int
    public let windowsSkipped: Int

    public init(
        moved: Int,
        alreadyInPlace: Int,
        failed: Int,
        appsNotRunning: Int,
        windowsNotFound: Int,
        appsLaunched: Int = 0,
        appsFailedToLaunch: Int = 0,
        windowsOnOtherSpaces: Int = 0,
        windowsSkipped: Int = 0
    ) {
        self.moved = moved
        self.alreadyInPlace = alreadyInPlace
        self.failed = failed
        self.appsNotRunning = appsNotRunning
        self.windowsNotFound = windowsNotFound
        self.appsLaunched = appsLaunched
        self.appsFailedToLaunch = appsFailedToLaunch
        self.windowsOnOtherSpaces = windowsOnOtherSpaces
        self.windowsSkipped = windowsSkipped
    }

    /// Builds a summary from the final plan, the outcome of each move, and any launches.
    /// Apps that failed to launch are reported once, as failures, not also as "not running".
    public init(plan: RestorePlan, outcomes: [MoveOutcome], launch: LaunchReport = .none) {
        let moved = outcomes.filter { $0 == .moved }.count
        let notRunning = Set(plan.appNotRunning.map(\.bundleID)).subtracting(launch.failed)
        self.init(
            moved: moved,
            alreadyInPlace: plan.alreadyInPlace,
            failed: outcomes.count - moved,
            appsNotRunning: notRunning.count,
            windowsNotFound: plan.windowNotFound.count,
            appsLaunched: launch.launched.count,
            appsFailedToLaunch: launch.failed.count,
            windowsOnOtherSpaces: plan.onOtherSpaces.count,
            windowsSkipped: plan.invalid.count
        )
    }

    /// e.g. "Restored 8 windows · 2 already in place · 1 app not running".
    public var text: String {
        var parts = ["Restored \(moved) \(Self.plural(moved, "window"))"]
        if alreadyInPlace > 0 {
            parts.append("\(alreadyInPlace) already in place")
        }
        if appsLaunched > 0 {
            parts.append("\(appsLaunched) \(Self.plural(appsLaunched, "app")) launched")
        }
        if appsFailedToLaunch > 0 {
            parts.append("\(appsFailedToLaunch) \(Self.plural(appsFailedToLaunch, "app")) couldn't be launched")
        }
        if failed > 0 {
            parts.append("\(failed) couldn't be moved")
        }
        if appsNotRunning > 0 {
            parts.append("\(appsNotRunning) \(Self.plural(appsNotRunning, "app")) not running")
        }
        if windowsNotFound > 0 {
            parts.append("\(windowsNotFound) \(Self.plural(windowsNotFound, "window")) not found")
        }
        if windowsSkipped > 0 {
            parts.append("\(windowsSkipped) \(Self.plural(windowsSkipped, "window")) skipped (damaged saved position)")
        }
        if windowsOnOtherSpaces > 0 {
            parts.append("\(windowsOnOtherSpaces) \(Self.plural(windowsOnOtherSpaces, "window")) on other desktops")
        }
        return parts.joined(separator: " · ")
    }

    private static func plural(_ count: Int, _ word: String) -> String {
        count == 1 ? word : word + "s"
    }
}
