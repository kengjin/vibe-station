import Foundation

/// What the menu bar shows for the current display situation.
public enum MenuBarStatus: Equatable, Sendable {
    /// Displays are changing, or the app has just started.
    case detecting
    /// The connected displays don't match any saved location yet.
    case newLocation(displayCount: Int)
    /// The connected displays match a saved location.
    case known(name: String)

    /// Text shown next to the menu bar icon.
    public var title: String {
        switch self {
        case .detecting: "Detecting…"
        case .newLocation: "New location"
        case let .known(name): name
        }
    }

    /// True when the menu should offer "Name this location…".
    public var needsName: Bool {
        if case .newLocation = self {
            return true
        }
        return false
    }
}
