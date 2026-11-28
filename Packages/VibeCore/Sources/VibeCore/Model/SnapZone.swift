import Foundation

/// A point in global AX (top-left origin) coordinates, e.g. the mouse cursor.
public struct Point: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A screen edge or corner that snaps a dragged window. Raw values are stored in settings.
public enum SnapZone: String, CaseIterable, Codable, Sendable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

    var isSide: Bool {
        self == .left || self == .right
    }

    var isTopOrBottom: Bool {
        self == .top || self == .bottom
    }
}

public extension WindowAction {
    /// Whether the action places a window somewhere fixed, so a snap area can use it.
    /// Restore, resizing and display moves depend on the window, not on where it's dropped.
    var isSnappable: Bool {
        ![.restore, .makeSmaller, .makeLarger, .nextDisplay, .previousDisplay].contains(self)
    }
}

/// What dropping a window in a zone does.
public enum SnapZoneAction: Hashable, Sendable {
    case none
    case action(WindowAction)
    /// Left or right edge: that half, but the top or bottom half near the corners.
    case halfWithCornerHalves
    /// Top or bottom edge: the third under the cursor, widening to two thirds toward the centre.
    case thirdsTowardCenter

    /// The choices offered for `zone`: None, the compounds that fit it, then every snappable action.
    public static func options(for zone: SnapZone) -> [Self] {
        var compounds: [Self] = []
        if zone.isSide {
            compounds.append(.halfWithCornerHalves)
        }
        if zone.isTopOrBottom {
            compounds.append(.thirdsTowardCenter)
        }
        return [.none] + compounds + WindowAction.allCases.filter(\.isSnappable).map(Self.action)
    }

    public func isAllowed(in zone: SnapZone) -> Bool {
        switch self {
        case .none: true
        case let .action(action): action.isSnappable
        case .halfWithCornerHalves: zone.isSide
        case .thirdsTowardCenter: zone.isTopOrBottom
        }
    }

    public var title: String {
        switch self {
        case .none: "None"
        case let .action(action): action.title
        case .halfWithCornerHalves: "Half, top/bottom near corners"
        case .thirdsTowardCenter: "Thirds, drag toward center"
        }
    }
}

extension SnapZoneAction: RawRepresentable {
    private static let noneValue = "none"
    private static let halfValue = "halfWithCornerHalves"
    private static let thirdsValue = "thirdsTowardCenter"

    /// Stored in settings. Single actions use the `WindowAction` raw value.
    public init?(rawValue: String) {
        switch rawValue {
        case Self.noneValue: self = .none
        case Self.halfValue: self = .halfWithCornerHalves
        case Self.thirdsValue: self = .thirdsTowardCenter
        default:
            guard let action = WindowAction(rawValue: rawValue) else { return nil }
            self = .action(action)
        }
    }

    public var rawValue: String {
        switch self {
        case .none: Self.noneValue
        case let .action(action): action.rawValue
        case .halfWithCornerHalves: Self.halfValue
        case .thirdsTowardCenter: Self.thirdsValue
        }
    }
}
