import Foundation

/// Something a keyboard shortcut (or, later, a snap area) does to the focused window.
///
/// Raw values are stored in settings, so never rename a case's raw value.
public enum WindowAction: String, CaseIterable, Codable, Sendable {
    case leftHalf, rightHalf, centerHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
    case maximize, almostMaximize, maximizeHeight
    case makeSmaller, makeLarger, center, restore
    case nextDisplay, previousDisplay

    /// The label shown in Settings.
    public var title: String {
        Self.titles[self] ?? rawValue
    }

    /// Whether pressing the action again on the same window steps ½ → ⅔ → ⅓.
    public var cycles: Bool {
        Self.cycling.contains(self)
    }

    private static let cycling: Set<Self> = [
        .leftHalf, .rightHalf, .topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight,
    ]

    private static let titles: [Self: String] = [
        .leftHalf: "Left Half", .rightHalf: "Right Half", .centerHalf: "Center Half",
        .topHalf: "Top Half", .bottomHalf: "Bottom Half",
        .topLeft: "Top Left", .topRight: "Top Right", .bottomLeft: "Bottom Left", .bottomRight: "Bottom Right",
        .firstThird: "First Third", .centerThird: "Center Third", .lastThird: "Last Third",
        .firstTwoThirds: "First Two Thirds", .lastTwoThirds: "Last Two Thirds",
        .maximize: "Maximize", .almostMaximize: "Almost Maximize", .maximizeHeight: "Maximize Height",
        .makeSmaller: "Make Smaller", .makeLarger: "Make Larger", .center: "Center", .restore: "Restore",
        .nextDisplay: "Next Display", .previousDisplay: "Previous Display",
    ]
}

/// How much of the screen a cycling action covers.
public enum SnapFraction: Equatable, Sendable {
    case half, twoThirds, oneThird

    public var value: Double {
        switch self {
        case .half: 1.0 / 2
        case .twoThirds: 2.0 / 3
        case .oneThird: 1.0 / 3
        }
    }

    /// ½ → ⅔ → ⅓ → ½.
    public var next: Self {
        switch self {
        case .half: .twoThirds
        case .twoThirds: .oneThird
        case .oneThird: .half
        }
    }
}

/// One screen: its full frame and the part not covered by the menu bar and Dock.
/// Both in global AX (top-left origin) coordinates.
public struct ScreenArea: Equatable, Sendable {
    public let frame: Rect
    public let visibleFrame: Rect

    public init(frame: Rect, visibleFrame: Rect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// The window a shortcut acts on, as read from the OS.
public struct FocusedWindow: Equatable, Sendable {
    /// The window server's ID. Nil when it can't be read; such windows still snap but aren't remembered.
    public let id: UInt32?
    public let bundleID: String
    public let frame: Rect
    public let isResizable: Bool
    public let isFullScreen: Bool

    public init(id: UInt32?, bundleID: String, frame: Rect, isResizable: Bool, isFullScreen: Bool) {
        self.id = id
        self.bundleID = bundleID
        self.frame = frame
        self.isResizable = isResizable
        self.isFullScreen = isFullScreen
    }
}

/// Tuning for the window actions.
public struct SnapMetrics: Equatable, Sendable {
    /// Almost Maximize covers this share of the visible frame in each direction.
    public let almostMaximizeScale: Double
    /// Make Smaller / Larger change each dimension by twice this, in points.
    public let resizeStep: Double
    public let minimumWidth: Double
    public let minimumHeight: Double
    /// Edges closer than this, in points, count as touching.
    public let edgeTolerance: Double

    public init(
        almostMaximizeScale: Double = 0.9,
        resizeStep: Double = 30,
        minimumWidth: Double = 200,
        minimumHeight: Double = 150,
        edgeTolerance: Double = 2
    ) {
        self.almostMaximizeScale = almostMaximizeScale
        self.resizeStep = resizeStep
        self.minimumWidth = minimumWidth
        self.minimumHeight = minimumHeight
        self.edgeTolerance = edgeTolerance
    }

    public static let standard = Self()
}
