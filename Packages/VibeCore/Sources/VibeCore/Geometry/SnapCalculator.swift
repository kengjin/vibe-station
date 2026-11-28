import Foundation

/// Works out where a window action puts a window. Pure maths on AX (top-left) frames.
public enum SnapCalculator {
    /// The screen the window is mostly on, or the nearest one if it's on none.
    public static func screen(for window: Rect, in screens: [ScreenArea]) -> ScreenArea? {
        let overlaps = screens.map { ($0, $0.frame.intersectionArea(with: window)) }
        if let best = overlaps.max(by: { $0.1 < $1.1 }), best.1 > 0 {
            return best.0
        }
        return screens.min { $0.frame.distance(to: window.center) < $1.frame.distance(to: window.center) }
    }

    /// The frame `action` gives `window`, rounded to whole points. Nil when the action
    /// has no geometric target (Restore) or there is no screen to use.
    public static func target(
        for action: WindowAction,
        window: Rect,
        screens: [ScreenArea],
        fraction: SnapFraction = .half,
        metrics: SnapMetrics = .standard
    ) -> Rect? {
        guard let screen = screen(for: window, in: screens) else { return nil }
        return target(for: action, window: window, on: screen, screens: screens, fraction: fraction, metrics: metrics)
    }

    /// The same, on a given screen: used by snap areas, where the screen is the one under
    /// the cursor rather than the one the window is mostly on.
    public static func target(
        for action: WindowAction,
        window: Rect,
        on screen: ScreenArea,
        screens: [ScreenArea],
        fraction: SnapFraction = .half,
        metrics: SnapMetrics = .standard
    ) -> Rect? {
        let visible = screen.visibleFrame
        switch action {
        case .restore:
            return nil
        case .nextDisplay, .previousDisplay:
            return displayMove(window, from: screen, in: screens, forward: action == .nextDisplay)
        case .makeSmaller, .makeLarger:
            let delta = 2 * metrics.resizeStep * (action == .makeLarger ? 1 : -1)
            return resized(window, by: delta, in: visible, metrics: metrics).roundedEdges
        case .center:
            return centered(width: window.width, height: window.height, in: visible).roundedEdges
        default:
            return region(for: action, window: window, visible: visible, fraction: fraction, metrics: metrics)?
                .roundedEdges
        }
    }

    /// The fixed regions of the visible frame: halves, quarters, thirds and maximize.
    private static func region(
        for action: WindowAction,
        window: Rect,
        visible: Rect,
        fraction: SnapFraction,
        metrics: SnapMetrics
    ) -> Rect? {
        if action.cycles {
            return cyclingRegion(for: action, visible: visible, share: fraction.value)
        }
        if let span = thirdSpans[action] {
            return thirds(visible, start: span.start, count: span.count)
        }
        switch action {
        case .centerHalf: return visible.slice(x: 0.25, width: 0.5)
        case .maximize: return visible
        case .almostMaximize:
            let scale = metrics.almostMaximizeScale
            return centered(width: visible.width * scale, height: visible.height * scale, in: visible)
        case .maximizeHeight: return Rect(x: window.x, y: visible.y, width: window.width, height: visible.height)
        default: return nil
        }
    }

    /// Halves and quarters, whose width (or height, for top and bottom halves) is `share`.
    private static func cyclingRegion(for action: WindowAction, visible: Rect, share: Double) -> Rect? {
        switch action {
        case .leftHalf: visible.slice(x: 0, width: share)
        case .rightHalf: visible.slice(x: 1 - share, width: share)
        case .topHalf: visible.slice(y: 0, height: share)
        case .bottomHalf: visible.slice(y: 1 - share, height: share)
        case .topLeft: visible.slice(x: 0, width: share).slice(y: 0, height: 0.5)
        case .topRight: visible.slice(x: 1 - share, width: share).slice(y: 0, height: 0.5)
        case .bottomLeft: visible.slice(x: 0, width: share).slice(y: 0.5, height: 0.5)
        case .bottomRight: visible.slice(x: 1 - share, width: share).slice(y: 0.5, height: 0.5)
        default: nil
        }
    }

    /// Where each thirds action starts and how many thirds it covers.
    private static let thirdSpans: [WindowAction: (start: Int, count: Int)] = [
        .firstThird: (0, 1), .centerThird: (1, 1), .lastThird: (2, 1),
        .firstTwoThirds: (0, 2), .lastTwoThirds: (1, 2),
    ]

    /// Thirds run left to right on landscape screens and top to bottom on portrait ones.
    private static func thirds(_ visible: Rect, start: Int, count: Int) -> Rect {
        let offset = Double(start) / 3
        let length = Double(count) / 3
        return visible.height > visible.width
            ? visible.slice(y: offset, height: length)
            : visible.slice(x: offset, width: length)
    }

    /// A rectangle of the given size centred in `area`. One larger than `area` keeps its
    /// size and is aligned to `area`'s top-left instead.
    static func centered(width: Double, height: Double, in area: Rect) -> Rect {
        Rect(
            x: area.x + (area.width - width) / 2,
            y: area.y + (area.height - height) / 2,
            width: width,
            height: height
        ).clamped(to: area)
    }

    /// Next or previous screen in left-to-right, then top-to-bottom order, keeping the
    /// window's position and size relative to the visible frame. Wraps around.
    private static func displayMove(
        _ window: Rect,
        from screen: ScreenArea,
        in screens: [ScreenArea],
        forward: Bool
    ) -> Rect? {
        let ordered = screens.sorted { ($0.frame.x, $0.frame.y) < ($1.frame.x, $1.frame.y) }
        guard ordered.count > 1, let index = ordered.firstIndex(of: screen) else { return nil }
        let step = forward ? 1 : ordered.count - 1
        let from = screen.visibleFrame
        let destination = ordered[(index + step) % ordered.count].visibleFrame
        let moved = Rect(
            x: destination.x + (window.x - from.x) / from.width * destination.width,
            y: destination.y + (window.y - from.y) / from.height * destination.height,
            width: window.width / from.width * destination.width,
            height: window.height / from.height * destination.height
        )
        return moved.roundedEdges.clamped(to: destination)
    }
}
