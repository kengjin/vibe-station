import Foundation

/// Sizes of the snap zones, in points.
public struct SnapZoneMetrics: Equatable, Sendable {
    /// How close to an edge the cursor must be.
    public let edgeMargin: Double
    /// How far along an edge from a corner still counts as that corner.
    public let cornerSize: Double
    /// The same, when the corner's other edge runs into another screen. The cursor can't stop
    /// at that edge (it moves onto the other screen), so the corner needs more room.
    public let sharedCornerSize: Double
    /// Share of a side edge, at each end, that gives the top or bottom half instead.
    public let cornerBandShare: Double

    public init(
        edgeMargin: Double = 5,
        cornerSize: Double = 60,
        sharedCornerSize: Double = 140,
        cornerBandShare: Double = 1.0 / 6
    ) {
        self.edgeMargin = edgeMargin
        self.cornerSize = cornerSize
        self.sharedCornerSize = sharedCornerSize
        self.cornerBandShare = cornerBandShare
    }

    public static let standard = Self()
}

/// Works out which zone the cursor is in and what dropping a window there does.
public enum SnapZoneResolver {
    public static func screen(containing point: Point, in screens: [ScreenArea]) -> ScreenArea? {
        screens.first { $0.frame.contains(point) }
    }

    /// The zone under the cursor, or nil. Edges that run into another screen never snap,
    /// so dragging a window across to the next display doesn't trigger them.
    public static func zone(
        at point: Point,
        on screen: ScreenArea,
        screens: [ScreenArea],
        metrics: SnapZoneMetrics = .standard
    ) -> SnapZone? {
        let edges = Edges(point: point, frame: screen.frame, screens: screens, metrics: metrics)
        let frame = screen.frame
        func reach(_ isFree: Bool) -> Double {
            isFree ? metrics.cornerSize : metrics.sharedCornerSize
        }
        let nearTopEnd = point.y <= frame.y + reach(edges.topFree)
        let nearBottomEnd = point.y >= frame.maxY - 1 - reach(edges.bottomFree)
        let nearLeftEnd = point.x <= frame.x + reach(edges.leftFree)
        let nearRightEnd = point.x >= frame.maxX - 1 - reach(edges.rightFree)
        if edges.left && nearTopEnd || edges.top && nearLeftEnd {
            return .topLeft
        }
        if edges.right && nearTopEnd || edges.top && nearRightEnd {
            return .topRight
        }
        if edges.left && nearBottomEnd || edges.bottom && nearLeftEnd {
            return .bottomLeft
        }
        if edges.right && nearBottomEnd || edges.bottom && nearRightEnd {
            return .bottomRight
        }
        if edges.left {
            return .left
        }
        if edges.right {
            return .right
        }
        if edges.top {
            return .top
        }
        return edges.bottom ? .bottom : nil
    }

    /// The window action for dropping in `zone` with the cursor at `point`.
    public static func action(
        for zone: SnapZone,
        at point: Point,
        on screen: ScreenArea,
        config: SnapAreaConfig,
        metrics: SnapZoneMetrics = .standard
    ) -> WindowAction? {
        let frame = screen.frame
        switch config.action(for: zone) {
        case .none:
            return nil
        case let .action(action):
            return action
        case .halfWithCornerHalves:
            guard zone.isSide else { return nil }
            let band = frame.height * metrics.cornerBandShare
            if point.y <= frame.y + band {
                return .topHalf
            }
            if point.y >= frame.maxY - band {
                return .bottomHalf
            }
            return zone == .left ? .leftHalf : .rightHalf
        case .thirdsTowardCenter:
            guard zone.isTopOrBottom else { return nil }
            return third(at: (point.x - frame.x) / frame.width)
        }
    }

    /// Outer sixths give a third; the next sixth inward widens it to two thirds.
    private static func third(at share: Double) -> WindowAction {
        switch share {
        case ..<(1.0 / 6): .firstThird
        case ..<(1.0 / 3): .firstTwoThirds
        case ..<(2.0 / 3): .centerThird
        case ..<(5.0 / 6): .lastTwoThirds
        default: .lastThird
        }
    }

    /// Which edges of the screen are free (no other screen beyond them, level with the cursor)
    /// and which free edges the cursor is at.
    private struct Edges {
        let leftFree: Bool
        let rightFree: Bool
        let topFree: Bool
        let bottomFree: Bool
        let left: Bool
        let right: Bool
        let top: Bool
        let bottom: Bool

        init(point: Point, frame: Rect, screens: [ScreenArea], metrics: SnapZoneMetrics) {
            let margin = metrics.edgeMargin
            func free(_ beyond: Point) -> Bool {
                SnapZoneResolver.screen(containing: beyond, in: screens) == nil
            }
            leftFree = free(Point(x: frame.x - 1, y: point.y))
            rightFree = free(Point(x: frame.maxX, y: point.y))
            topFree = free(Point(x: point.x, y: frame.y - 1))
            bottomFree = free(Point(x: point.x, y: frame.maxY))
            left = leftFree && point.x <= frame.x + margin
            right = rightFree && point.x >= frame.maxX - 1 - margin
            top = topFree && point.y <= frame.y + margin
            bottom = bottomFree && point.y >= frame.maxY - 1 - margin
        }
    }
}

extension Rect {
    /// Whether `point` is inside, counting the left and top edges but not the right and bottom.
    func contains(_ point: Point) -> Bool {
        point.x >= x && point.x < maxX && point.y >= y && point.y < maxY
    }
}
