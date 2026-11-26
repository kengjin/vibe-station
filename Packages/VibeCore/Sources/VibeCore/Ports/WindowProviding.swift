import Foundation

public enum WindowReadError: Error, Equatable, Sendable {
    /// The app hasn't been granted Accessibility access.
    case accessibilityNotGranted
    /// Reading windows failed for another reason.
    case readFailed(String)
}

/// Reads the windows of all apps that can own windows (Dock apps and menu-bar apps).
///
/// Implemented with the Accessibility API in the app; tests use a fake.
/// May block briefly on unresponsive apps, so callers run it off the main actor.
public protocol WindowProviding: Sendable {
    func snapshot() throws(WindowReadError) -> [WindowSnapshot]
}

/// Whether this process may read and move other apps' windows.
public protocol AccessibilityPermission: Sendable {
    var isGranted: Bool { get }
    /// Shows the system prompt and opens the Accessibility settings pane.
    func request()
}
