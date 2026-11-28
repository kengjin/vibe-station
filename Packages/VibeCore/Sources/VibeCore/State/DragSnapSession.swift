import Foundation

/// What a drag needs to know about the screens and settings, fixed when it starts.
public struct DragSnapContext: Equatable, Sendable {
    public let screens: [ScreenArea]
    public let config: SnapAreaConfig
    public let zoneMetrics: SnapZoneMetrics
    public let snapMetrics: SnapMetrics

    public init(
        screens: [ScreenArea],
        config: SnapAreaConfig,
        zoneMetrics: SnapZoneMetrics = .standard,
        snapMetrics: SnapMetrics = .standard
    ) {
        self.screens = screens
        self.config = config
        self.zoneMetrics = zoneMetrics
        self.snapMetrics = snapMetrics
    }
}

/// The window under the cursor when a drag started, and what we remember about it.
public struct DragStart: Equatable, Sendable {
    public let window: FocusedWindow
    public let cursor: Point
    /// Where the last snap or shortcut put this window, if anywhere.
    public let snappedFrame: Rect?
    /// Where it was before that.
    public let originalFrame: Rect?

    public init(window: FocusedWindow, cursor: Point, snappedFrame: Rect?, originalFrame: Rect?) {
        self.window = window
        self.cursor = cursor
        self.snappedFrame = snappedFrame
        self.originalFrame = originalFrame
    }
}

/// What the app should do in response to a drag event.
public enum DragSnapEffect: Equatable, Sendable {
    /// Unsnap: give the window back its size from before the snap.
    case restoreSize(Rect)
    case showFootprint(Rect)
    case hideFootprint
    /// Move the window to `target`. `before` is where it was, for Restore.
    case snap(WindowAction, target: Rect, before: Rect)
}

/// Follows one mouse drag: decides whether a window is being moved, which zone the cursor
/// is in, and what to snap on release. Pure: every event returns the next session and effects.
public struct DragSnapSession: Equatable, Sendable {
    struct Footprint: Equatable {
        let zone: SnapZone
        let action: WindowAction
        let target: Rect
    }

    struct Drag: Equatable {
        let start: DragStart
        let context: DragSnapContext
        /// The window's frame before any snap, after an unsnap if there was one.
        let before: Rect
        let footprint: Footprint?

        func with(footprint: Footprint?) -> Drag {
            Drag(start: start, context: context, before: before, footprint: footprint)
        }
    }

    enum Phase: Equatable {
        case idle
        /// Mouse down on a window; not yet known to be a move.
        case pending(DragStart, DragSnapContext)
        case moving(Drag)
        /// A resize, or something else that isn't a window move.
        case ignoring
    }

    let phase: Phase

    public static let idle = Self(phase: .idle)

    /// True until the drag is known to be a move or not: the adapter reads the window frame
    /// only while this is set.
    public var needsWindowFrame: Bool {
        if case .pending = phase {
            return true
        }
        return false
    }

    public func began(_ start: DragStart, context: DragSnapContext) -> Self {
        Self(phase: .pending(start, context))
    }

    /// The cursor moved. `windowFrame` is the window's frame if it was read for this event.
    public func dragged(to cursor: Point, windowFrame: Rect?) -> (Self, [DragSnapEffect]) {
        switch phase {
        case .idle, .ignoring:
            (self, [])
        case let .pending(start, context):
            confirm(start, context: context, cursor: cursor, windowFrame: windowFrame)
        case let .moving(drag):
            Self.track(drag, cursor: cursor)
        }
    }

    /// The mouse button came up: snap if the cursor is in a zone.
    public func ended() -> (Self, [DragSnapEffect]) {
        guard case let .moving(drag) = phase, let footprint = drag.footprint else { return (.idle, []) }
        return (.idle, [.hideFootprint, .snap(footprint.action, target: footprint.target, before: drag.before)])
    }

    /// A move changes the window's origin but not its size; a resize changes its size.
    private func confirm(
        _ start: DragStart,
        context: DragSnapContext,
        cursor: Point,
        windowFrame: Rect?
    ) -> (Self, [DragSnapEffect]) {
        guard let frame = windowFrame else { return (self, []) }
        let initial = start.window.frame
        let tolerance = SnapCycle.tolerance
        if abs(frame.width - initial.width) > tolerance || abs(frame.height - initial.height) > tolerance {
            return (Self(phase: .ignoring), [])
        }
        if abs(frame.x - initial.x) <= tolerance, abs(frame.y - initial.y) <= tolerance {
            return (self, [])
        }
        let restored = Self.unsnapFrame(start, context: context, cursor: cursor, frame: frame)
        let drag = Drag(start: start, context: context, before: restored ?? initial, footprint: nil)
        let (next, effects) = Self.track(drag, cursor: cursor)
        return (next, restored.map { [.restoreSize($0)] + effects } ?? effects)
    }

    /// The original size, placed so the cursor stays at the same share of the title bar.
    /// Only for a window still the size we last snapped it to.
    private static func unsnapFrame(_ start: DragStart, context: DragSnapContext, cursor: Point, frame: Rect) -> Rect? {
        guard context.config.restoresSizeOnUnsnap, let snapped = start.snappedFrame,
              let original = start.originalFrame,
              // Size only: by the time the frame is first read the window is already moving.
              abs(start.window.frame.width - snapped.width) <= SnapCycle.tolerance,
              abs(start.window.frame.height - snapped.height) <= SnapCycle.tolerance,
              frame.width > 0 else { return nil }
        let share = (cursor.x - frame.x) / frame.width
        return Rect(x: cursor.x - share * original.width, y: frame.y, width: original.width, height: original.height)
            .roundedEdges
    }

    private static func track(_ drag: Drag, cursor: Point) -> (Self, [DragSnapEffect]) {
        let footprint = footprint(for: drag, at: cursor)
        guard footprint != drag.footprint else { return (Self(phase: .moving(drag)), []) }
        let effect = footprint.map { DragSnapEffect.showFootprint($0.target) } ?? .hideFootprint
        return (Self(phase: .moving(drag.with(footprint: footprint))), [effect])
    }

    private static func footprint(for drag: Drag, at cursor: Point) -> Footprint? {
        let context = drag.context
        guard let screen = SnapZoneResolver.screen(containing: cursor, in: context.screens),
              let zone = SnapZoneResolver.zone(
                  at: cursor, on: screen, screens: context.screens, metrics: context.zoneMetrics
              ),
              let action = SnapZoneResolver.action(
                  for: zone, at: cursor, on: screen, config: context.config, metrics: context.zoneMetrics
              )
        else { return nil }
        // Same zone and action as last time: the target can't have changed.
        if let current = drag.footprint, current.zone == zone, current.action == action {
            return current
        }
        // The window as it would be under the cursor, for actions that keep its size.
        let size = drag.before
        let window = Rect(x: cursor.x - size.width / 2, y: cursor.y, width: size.width, height: size.height)
        return SnapCalculator.target(
            for: action, window: window, on: screen, screens: context.screens, metrics: context.snapMetrics
        ).map { Footprint(zone: zone, action: action, target: $0) }
    }
}
