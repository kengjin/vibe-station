import Foundation

/// Rectangle helpers for the window actions.
extension Rect {
    var maxX: Double {
        x + width
    }

    var maxY: Double {
        y + height
    }

    /// A vertical strip: `x` and `width` are shares of this rectangle's width.
    func slice(x start: Double, width share: Double) -> Rect {
        Rect(x: x + width * start, y: y, width: width * share, height: height)
    }

    /// A horizontal strip: `y` and `height` are shares of this rectangle's height.
    func slice(y start: Double, height share: Double) -> Rect {
        Rect(x: x, y: y + height * start, width: width, height: height * share)
    }

    /// Rounds each edge to a whole point, so neighbouring regions share an edge with no gap.
    var roundedEdges: Rect {
        let left = x.rounded()
        let top = y.rounded()
        return Rect(x: left, y: top, width: maxX.rounded() - left, height: maxY.rounded() - top)
    }

    /// Moved (not resized) so it lies inside `area` where it fits; aligned to `area`'s
    /// top-left where it is larger.
    func clamped(to area: Rect) -> Rect {
        Rect(
            x: max(area.x, min(x, area.maxX - width)),
            y: max(area.y, min(y, area.maxY - height)),
            width: width,
            height: height
        )
    }

    func isClose(to other: Rect, tolerance: Double) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
            && abs(maxX - other.maxX) <= tolerance && abs(maxY - other.maxY) <= tolerance
    }
}

/// One axis of a rectangle, for code that treats width and height the same way.
struct Span: Equatable {
    let origin: Double
    let length: Double

    var end: Double {
        origin + length
    }
}

extension SnapCalculator {
    /// Make Smaller / Larger: changes each dimension by `delta`, keeping edges that touch
    /// the screen in place, within the minimum size and the visible frame.
    static func resized(_ window: Rect, by delta: Double, in visible: Rect, metrics: SnapMetrics) -> Rect {
        let horizontal = resize(
            Span(origin: window.x, length: window.width), by: delta,
            within: Span(origin: visible.x, length: visible.width),
            minimum: metrics.minimumWidth, tolerance: metrics.edgeTolerance
        )
        let vertical = resize(
            Span(origin: window.y, length: window.height), by: delta,
            within: Span(origin: visible.y, length: visible.height),
            minimum: metrics.minimumHeight, tolerance: metrics.edgeTolerance
        )
        return Rect(x: horizontal.origin, y: vertical.origin, width: horizontal.length, height: vertical.length)
    }

    private static func resize(
        _ span: Span, by delta: Double, within area: Span, minimum: Double, tolerance: Double
    ) -> Span {
        // Never grow a window that is already below the minimum, or shrink one larger than the screen.
        let length = delta < 0
            ? max(span.length + delta, min(minimum, span.length))
            : min(span.length + delta, max(area.length, span.length))
        let change = length - span.length
        let startAnchored = abs(span.origin - area.origin) <= tolerance
        let endAnchored = abs(span.end - area.end) <= tolerance
        let origin = switch (startAnchored, endAnchored) {
        case (true, false): span.origin
        case (false, true): span.origin - change
        default: span.origin - change / 2
        }
        let clamped = max(area.origin, min(origin, area.end - length))
        return Span(origin: length > area.length ? area.origin : clamped, length: length)
    }

    /// Places a window of a fixed size in `target`: against the target's edges that touch
    /// the visible frame, centred along an axis where both or neither edge does.
    static func placed(width: Double, height: Double, in target: Rect, visible: Rect, tolerance: Double) -> Rect {
        let x = align(
            length: width, in: Span(origin: target.x, length: target.width),
            area: Span(origin: visible.x, length: visible.width), tolerance: tolerance
        )
        let y = align(
            length: height, in: Span(origin: target.y, length: target.height),
            area: Span(origin: visible.y, length: visible.height), tolerance: tolerance
        )
        return Rect(x: x, y: y, width: width, height: height).roundedEdges.clamped(to: visible)
    }

    private static func align(length: Double, in target: Span, area: Span, tolerance: Double) -> Double {
        let touchesStart = abs(target.origin - area.origin) <= tolerance
        let touchesEnd = abs(target.end - area.end) <= tolerance
        return switch (touchesStart, touchesEnd) {
        case (true, false): target.origin
        case (false, true): target.end - length
        default: target.origin + (target.length - length) / 2
        }
    }
}
