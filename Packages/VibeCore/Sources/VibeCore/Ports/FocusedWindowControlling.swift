import Foundation

/// A handle on the focused window, read once. `setFrame` blocks on Accessibility,
/// so callers run it off the main actor.
public protocol FocusedWindowHandle: Sendable {
    var window: FocusedWindow { get }
    /// Sets the frame and reads it back.
    func setFrame(_ target: Rect) -> MoveOutcome
}

/// Finds the focused window of the frontmost app. Implemented with Accessibility in the app;
/// tests use a fake. Blocking, so callers run it off the main actor.
public protocol FocusedWindowControlling: Sendable {
    /// Nil when no app has a focused window.
    func focusedWindow() throws(WindowReadError) -> (any FocusedWindowHandle)?
}

/// The connected screens with their usable areas. Read on the main actor.
@MainActor
public protocol ScreenAreaProviding {
    func screenAreas() -> [ScreenArea]
}
