import Foundation

/// The snap-area settings: what each zone does, and the four switches.
public struct SnapAreaConfig: Equatable, Sendable {
    /// Snap windows by dragging them to a screen edge or corner.
    public let isEnabled: Bool
    /// Put a snapped window back to its earlier size when it's dragged away.
    public let restoresSizeOnUnsnap: Bool
    public let hapticFeedback: Bool
    /// Slide the footprint between zones instead of jumping.
    public let animatesFootprint: Bool
    private let zoneActions: [SnapZone: SnapZoneAction]

    public static let defaultActions: [SnapZone: SnapZoneAction] = [
        .topLeft: .action(.topLeft), .top: .action(.maximize), .topRight: .action(.topRight),
        .left: .halfWithCornerHalves, .right: .halfWithCornerHalves,
        .bottomLeft: .action(.bottomLeft), .bottom: .thirdsTowardCenter, .bottomRight: .action(.bottomRight),
    ]

    public static let standard = Self(storedActions: [:])

    /// Builds the settings from stored values. Unknown zones are dropped, and unknown or
    /// unsuitable actions fall back to the zone's default, since the defaults file can be edited.
    public init(
        storedActions: [String: String],
        isEnabled: Bool = true,
        restoresSizeOnUnsnap: Bool = true,
        hapticFeedback: Bool = false,
        animatesFootprint: Bool = false
    ) {
        let valid = storedActions.compactMap { key, value -> (SnapZone, SnapZoneAction)? in
            guard let zone = SnapZone(rawValue: key), let action = SnapZoneAction(rawValue: value),
                  action.isAllowed(in: zone) else { return nil }
            return (zone, action)
        }
        self.init(
            zoneActions: Self.defaultActions.merging(valid) { $1 },
            isEnabled: isEnabled,
            restoresSizeOnUnsnap: restoresSizeOnUnsnap,
            hapticFeedback: hapticFeedback,
            animatesFootprint: animatesFootprint
        )
    }

    private init(
        zoneActions: [SnapZone: SnapZoneAction],
        isEnabled: Bool,
        restoresSizeOnUnsnap: Bool,
        hapticFeedback: Bool,
        animatesFootprint: Bool
    ) {
        self.zoneActions = zoneActions
        self.isEnabled = isEnabled
        self.restoresSizeOnUnsnap = restoresSizeOnUnsnap
        self.hapticFeedback = hapticFeedback
        self.animatesFootprint = animatesFootprint
    }

    public func action(for zone: SnapZone) -> SnapZoneAction {
        zoneActions[zone] ?? Self.defaultActions[zone] ?? .none
    }

    /// The zone actions as stored in settings: zone raw value → action raw value.
    public var storedActions: [String: String] {
        Dictionary(uniqueKeysWithValues: zoneActions.map { ($0.key.rawValue, $0.value.rawValue) })
    }

    /// A copy with `zone` set to `action`. An action that doesn't suit the zone is ignored.
    public func setting(_ zone: SnapZone, to action: SnapZoneAction) -> Self {
        action.isAllowed(in: zone) ? forcing(zone, to: action) : self
    }

    /// A copy with any of the switches changed.
    public func with(
        isEnabled: Bool? = nil,
        restoresSizeOnUnsnap: Bool? = nil,
        hapticFeedback: Bool? = nil,
        animatesFootprint: Bool? = nil
    ) -> Self {
        Self(
            zoneActions: zoneActions,
            isEnabled: isEnabled ?? self.isEnabled,
            restoresSizeOnUnsnap: restoresSizeOnUnsnap ?? self.restoresSizeOnUnsnap,
            hapticFeedback: hapticFeedback ?? self.hapticFeedback,
            animatesFootprint: animatesFootprint ?? self.animatesFootprint
        )
    }

    /// Sets an action without checking it suits the zone. For tests of the resolver's guards.
    func forcing(_ zone: SnapZone, to action: SnapZoneAction) -> Self {
        Self(
            zoneActions: zoneActions.merging([zone: action]) { $1 },
            isEnabled: isEnabled,
            restoresSizeOnUnsnap: restoresSizeOnUnsnap,
            hapticFeedback: hapticFeedback,
            animatesFootprint: animatesFootprint
        )
    }
}
