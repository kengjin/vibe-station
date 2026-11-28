import Foundation

/// A handle on the focused window, read once. `setFrame` blocks on Accessibility,
/// so callers run it off the main actor.
public protocol FocusedWindowHandle: Sendable {
    var window: FocusedWindow { get }
    /// Sets the frame and reads it back.
    func setFrame(_ target: Rect) -> MoveOutcome
    /// Reads the window's frame now, e.g. while it's being dragged. Nil if it can't be read.
    func currentFrame() -> Rect?
}

/// Finds the focused window of the frontmost app. Implemented with Accessibility in the app;
/// tests use a fake. Blocking, so callers run it off the main actor.
public protocol FocusedWindowControlling: Sendable {
    /// Nil when no app has a focused window.
    func focusedWindow() throws(WindowReadError) -> (any FocusedWindowHandle)?
}

/// Finds the window under a point, for snap areas. Blocking, so callers run it off the main actor.
public protocol WindowLocating: Sendable {
    /// The standard window at `point` (AX coordinates), or nil if there is none.
    func window(at point: Point) throws(WindowReadError) -> (any FocusedWindowHandle)?
}

/// The connected screens with their usable areas. Read on the main actor.
@MainActor
public protocol ScreenAreaProviding {
    func screenAreas() -> [ScreenArea]
}
