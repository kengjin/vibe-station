import ApplicationServices
import CoreGraphics
import VibeCore

/// Sets window frames through Accessibility. Shared by restores and the window shortcuts.
enum AXFrameWriter {
    private static let enhancedUI = "AXEnhancedUserInterface"
    /// Largest per-edge difference, in points, still counted as in place.
    static let tolerance: Double = 2

    /// Turns off enhanced UI (which makes Chrome and Electron animate) and returns a closure that restores it.
    static func suspendEnhancedUI(of app: AXUIElement?) -> () -> Void {
        guard let app, app.bool(enhancedUI) == true else { return {} }
        _ = app.set(enhancedUI, bool: false)
        return { _ = app.set(enhancedUI, bool: true) }
    }

    /// Sets size, position, then size again, because macOS clamps a window's size to the display it is on.
    ///
    /// Only a position error fails the move: fixed-size windows reject size changes but can still be
    /// moved, and `verify` reports a mismatch if the result is off.
    static func setFrame(_ target: Rect, on window: AXUIElement) -> AXError? {
        let size = CGSize(width: target.width, height: target.height)
        _ = window.set(kAXSizeAttribute, size: size)
        let positionCode = window.set(kAXPositionAttribute, point: CGPoint(x: target.x, y: target.y))
        _ = window.set(kAXSizeAttribute, size: size)
        return positionCode == .success ? nil : positionCode
    }

    /// The window's current frame, if it can be read.
    static func frame(of window: AXUIElement) -> Rect? {
        guard let origin = window.point(kAXPositionAttribute), let size = window.size(kAXSizeAttribute) else {
            return nil
        }
        return Rect(x: origin.x, y: origin.y, width: size.width, height: size.height)
    }

    /// Reads the frame back and compares it with `target`.
    static func verify(_ window: AXUIElement, target: Rect) -> MoveOutcome {
        guard let actual = frame(of: window) else { return .failed("Couldn't read the window back") }
        return isClose(actual, target) ? .moved : .mismatch(actual: actual)
    }

    private static func isClose(_ lhs: Rect, _ rhs: Rect) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance
            && abs(lhs.y - rhs.y) <= tolerance
            && abs((lhs.x + lhs.width) - (rhs.x + rhs.width)) <= tolerance
            && abs((lhs.y + lhs.height) - (rhs.y + rhs.height)) <= tolerance
    }
}
