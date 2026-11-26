import Foundation

extension Rect {
    public var center: (x: Double, y: Double) {
        (x + width / 2, y + height / 2)
    }

    /// Area of the overlap with `other`; 0 if they do not overlap.
    func intersectionArea(with other: Rect) -> Double {
        let overlapWidth = min(x + width, other.x + other.width) - max(x, other.x)
        let overlapHeight = min(y + height, other.y + other.height) - max(y, other.y)
        return overlapWidth > 0 && overlapHeight > 0 ? overlapWidth * overlapHeight : 0
    }

    /// Distance from `point` to this rectangle; 0 if the point is inside.
    func distance(to point: (x: Double, y: Double)) -> Double {
        let deltaX = max(x - point.x, 0, point.x - (x + width))
        let deltaY = max(y - point.y, 0, point.y - (y + height))
        return (deltaX * deltaX + deltaY * deltaY).squareRoot()
    }
}

/// Converts between global window frames and display-relative saved frames.
/// All frames share one global top-left-origin space (see `Rect`).
public enum LayoutGeometry {
    /// Tolerance in points when checking that a saved frame still fits a display.
    private static let fitTolerance: Double = 1

    /// Display the window is mostly on: largest intersection area. If the window
    /// overlaps no display, the display nearest to the window's centre. Ties go
    /// to the earlier display. Nil only if `displays` is empty.
    public static func display(for frame: Rect, in displays: [DisplayInfo]) -> DisplayInfo? {
        var best: (display: DisplayInfo, overlap: Double)?
        for display in displays {
            let overlap = frame.intersectionArea(with: display.frame)
            if overlap > (best?.overlap ?? 0) {
                best = (display, overlap)
            }
        }
        return best?.display ?? nearest(to: frame.center, in: displays)
    }

    /// Builds the saved record for a window on `display`.
    public static func record(for snapshot: WindowSnapshot, on display: DisplayInfo) -> WindowRecord {
        let origin = display.frame
        let inDisplay = Rect(
            x: snapshot.frame.x - origin.x,
            y: snapshot.frame.y - origin.y,
            width: snapshot.frame.width,
            height: snapshot.frame.height
        )
        return WindowRecord(
            bundleID: snapshot.bundleID,
            appPath: snapshot.appPath,
            appName: snapshot.appName,
            title: snapshot.title,
            indexInApp: snapshot.indexInApp,
            displayKey: display.key,
            frameInDisplay: inDisplay,
            relativeFrame: relative(inDisplay, to: origin),
            isMinimized: snapshot.isMinimized
        )
    }

    /// Global frame to restore `record` on `display`. Keeps the saved in-display
    /// position when it still fits; otherwise scales the relative frame.
    public static func absoluteFrame(for record: WindowRecord, on display: DisplayInfo) -> Rect {
        let target = display.frame
        let saved = record.frameInDisplay
        if fits(saved, in: target) {
            return rounded(Rect(x: target.x + saved.x, y: target.y + saved.y, width: saved.width, height: saved.height))
        }
        let fraction = record.relativeFrame
        return rounded(Rect(
            x: target.x + fraction.x * target.width,
            y: target.y + fraction.y * target.height,
            width: fraction.width * target.width,
            height: fraction.height * target.height
        ))
    }

    private static func nearest(to point: (x: Double, y: Double), in displays: [DisplayInfo]) -> DisplayInfo? {
        var best: (display: DisplayInfo, distance: Double)?
        for display in displays {
            let distance = display.frame.distance(to: point)
            if distance < (best?.distance ?? .infinity) {
                best = (display, distance)
            }
        }
        return best?.display
    }

    private static func relative(_ frame: Rect, to display: Rect) -> Rect {
        guard display.width > 0, display.height > 0 else {
            return Rect(x: 0, y: 0, width: 0, height: 0)
        }
        return Rect(
            x: frame.x / display.width,
            y: frame.y / display.height,
            width: frame.width / display.width,
            height: frame.height / display.height
        )
    }

    private static func fits(_ frame: Rect, in display: Rect) -> Bool {
        frame.x >= -fitTolerance
            && frame.y >= -fitTolerance
            && frame.x + frame.width <= display.width + fitTolerance
            && frame.y + frame.height <= display.height + fitTolerance
    }

    private static func rounded(_ rect: Rect) -> Rect {
        Rect(x: rect.x.rounded(), y: rect.y.rounded(), width: rect.width.rounded(), height: rect.height.rounded())
    }
}
