import Foundation

/// What a window action will do: the frame to set and the cycle step it used.
public struct WindowActionPlan: Equatable, Sendable {
    public let target: Rect
    public let fraction: SnapFraction

    public init(target: Rect, fraction: SnapFraction) {
        self.target = target
        self.fraction = fraction
    }
}

/// Turns a key press into a target frame, using what earlier presses left behind.
public enum WindowActionPlanner {
    /// The plan for `action`, or nil when there is nothing to do: no screen, Restore with
    /// nothing remembered, a fixed-size window asked to resize, or already in place.
    ///
    /// A cycling action whose step would leave the window where it is (it's already at that
    /// half, or an app's minimum width makes two steps the same) moves on to the next step.
    public static func plan(
        _ action: WindowAction,
        window: FocusedWindow,
        screens: [ScreenArea],
        state: WindowActionState,
        metrics: SnapMetrics = .standard
    ) -> WindowActionPlan? {
        let first = state.cycle.fraction(for: action, windowID: window.id, frame: window.frame)
        let fractions = action.cycles ? [first, first.next, first.next.next] : [first]
        let candidate = { (fraction: SnapFraction) -> Rect? in
            let raw = action == .restore
                ? window.id.flatMap { state.history.original(for: $0) }
                : SnapCalculator.target(
                    for: action, window: window.frame, screens: screens, fraction: fraction, metrics: metrics
                )
            return raw.flatMap { fitted($0, window: window, action: action, screens: screens, metrics: metrics) }
        }
        for fraction in fractions {
            if let target = candidate(fraction), !target.isClose(to: window.frame, tolerance: SnapCycle.tolerance) {
                return WindowActionPlan(target: target, fraction: fraction)
            }
        }
        return nil
    }

    /// Where to move a window that came out larger than `target` (apps with a minimum size),
    /// so it still sits against the target's screen edges. Nil when no correction is needed.
    public static func realigned(
        actual: Rect,
        target: Rect,
        screens: [ScreenArea],
        metrics: SnapMetrics = .standard
    ) -> Rect? {
        guard let screen = SnapCalculator.screen(for: target, in: screens) else { return nil }
        let corrected = SnapCalculator.placed(
            width: actual.width, height: actual.height, in: target,
            visible: screen.visibleFrame, tolerance: metrics.edgeTolerance
        )
        return corrected.isClose(to: actual, tolerance: metrics.edgeTolerance) ? nil : corrected
    }

    /// A fixed-size window keeps its size and is placed inside the target instead.
    private static func fitted(
        _ target: Rect,
        window: FocusedWindow,
        action: WindowAction,
        screens: [ScreenArea],
        metrics: SnapMetrics
    ) -> Rect? {
        guard !window.isResizable, action != .restore else { return target }
        guard action != .makeSmaller, action != .makeLarger,
              let screen = SnapCalculator.screen(for: target, in: screens) else { return nil }
        return SnapCalculator.placed(
            width: window.frame.width, height: window.frame.height, in: target,
            visible: screen.visibleFrame, tolerance: metrics.edgeTolerance
        )
    }
}
