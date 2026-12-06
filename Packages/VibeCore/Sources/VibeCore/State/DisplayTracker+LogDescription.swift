import Foundation

/// One-line descriptions for the diagnostic log. They never include window titles.
public extension DisplayEvent {
    var logDescription: String {
        switch self {
        case .reconfigurationBegan: "reconfiguration began"
        case .reconfigurationEnded: "reconfiguration ended"
        case let .settled(displays): "settled on \(displays.count) display(s)"
        case let .locationsUpdated(locations): "locations updated (\(locations.count))"
        case .sessionLocked: "screen locked"
        case .sessionUnlocked: "screen unlocked"
        }
    }
}

public extension DisplayTracker {
    var logDescription: String {
        "\(phaseDescription), \(isSessionLocked ? "locked" : "unlocked"), generation \(generation)"
    }

    private var phaseDescription: String {
        switch phase {
        case .starting: "starting"
        case .reconfiguring: "reconfiguring"
        case let .stable(.known(location, displays)): "stable at \"\(location.name)\" (\(displays.count) display(s))"
        case let .stable(.unknown(_, displays)): "stable at an unnamed location (\(displays.count) display(s))"
        }
    }
}
