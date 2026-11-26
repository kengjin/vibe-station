import Foundation

/// One window as read from the OS, before filtering. Frames are global
/// (top-left origin, see `Rect`).
public struct WindowSnapshot: Equatable, Sendable {
    public let bundleID: String
    /// Path of the app bundle, used to relaunch it on restore.
    public let appPath: String
    public let appName: String
    public let title: String
    /// Position in the app's window list (0 = frontmost), for fallback matching.
    public let indexInApp: Int
    public let frame: Rect
    /// `kAXSubroleAttribute`, e.g. `AXStandardWindow`, `AXDialog`. Nil if unreadable.
    public let subrole: String?
    public let isMinimized: Bool
    public let isFullScreen: Bool

    public init(
        bundleID: String,
        appPath: String,
        appName: String,
        title: String,
        indexInApp: Int,
        frame: Rect,
        subrole: String?,
        isMinimized: Bool,
        isFullScreen: Bool
    ) {
        self.bundleID = bundleID
        self.appPath = appPath
        self.appName = appName
        self.title = title
        self.indexInApp = indexInApp
        self.frame = frame
        self.subrole = subrole
        self.isMinimized = isMinimized
        self.isFullScreen = isFullScreen
    }
}

/// A saved window position, relative to the display it was on.
public struct WindowRecord: Equatable, Hashable, Codable, Sendable {
    public let bundleID: String
    public let appPath: String
    public let appName: String
    public let title: String
    public let indexInApp: Int
    /// `DisplayInfo.key` of the display the window was mostly on.
    public let displayKey: String
    /// Frame in points, relative to that display's top-left corner.
    public let frameInDisplay: Rect
    /// Frame as 0…1 fractions of that display's size, used if its resolution changed.
    public let relativeFrame: Rect
    public let isMinimized: Bool

    public init(
        bundleID: String,
        appPath: String,
        appName: String,
        title: String,
        indexInApp: Int,
        displayKey: String,
        frameInDisplay: Rect,
        relativeFrame: Rect,
        isMinimized: Bool
    ) {
        self.bundleID = bundleID
        self.appPath = appPath
        self.appName = appName
        self.title = title
        self.indexInApp = indexInApp
        self.displayKey = displayKey
        self.frameInDisplay = frameInDisplay
        self.relativeFrame = relativeFrame
        self.isMinimized = isMinimized
    }
}

/// All saved windows for one location at one moment.
public struct Layout: Equatable, Hashable, Codable, Sendable {
    public let windows: [WindowRecord]
    public let capturedAt: Date

    public init(windows: [WindowRecord], capturedAt: Date) {
        self.windows = windows
        self.capturedAt = capturedAt
    }

    /// Number of distinct apps in the layout.
    public var appCount: Int {
        Set(windows.map(\.bundleID)).count
    }
}
