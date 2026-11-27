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
    /// The window server's ID, when it could be read. Used to tell visible
    /// windows apart from the same windows listed on other desktops.
    public let windowID: UInt32?

    public init(
        bundleID: String,
        appPath: String,
        appName: String,
        title: String,
        indexInApp: Int,
        frame: Rect,
        subrole: String?,
        isMinimized: Bool,
        isFullScreen: Bool,
        windowID: UInt32? = nil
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
        self.windowID = windowID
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
    /// Desktop number (1 = first) on its display, when Spaces support is on. Nil otherwise,
    /// and in files saved before Phase 7.
    public let spaceIndex: Int?

    public init(
        bundleID: String,
        appPath: String,
        appName: String,
        title: String,
        indexInApp: Int,
        displayKey: String,
        frameInDisplay: Rect,
        relativeFrame: Rect,
        isMinimized: Bool,
        spaceIndex: Int? = nil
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
        self.spaceIndex = spaceIndex
    }

    /// False for a record that a damaged or hand-edited file could contain: no
    /// bundle ID, or a frame that isn't safe to restore. Such records are kept in
    /// the file but skipped (and reported) by restore.
    public var isRestorable: Bool {
        !bundleID.isEmpty && frameInDisplay.isPlausibleFrame && relativeFrame.isPlausibleRelativeFrame
    }

    public func withSpaceIndex(_ index: Int?) -> WindowRecord {
        WindowRecord(
            bundleID: bundleID, appPath: appPath, appName: appName, title: title, indexInApp: indexInApp,
            displayKey: displayKey, frameInDisplay: frameInDisplay, relativeFrame: relativeFrame,
            isMinimized: isMinimized, spaceIndex: index
        )
    }

    public func withTitle(_ newTitle: String) -> WindowRecord {
        WindowRecord(
            bundleID: bundleID, appPath: appPath, appName: appName, title: newTitle, indexInApp: indexInApp,
            displayKey: displayKey, frameInDisplay: frameInDisplay, relativeFrame: relativeFrame,
            isMinimized: isMinimized, spaceIndex: spaceIndex
        )
    }
}

/// All saved windows for one location at one moment.
public struct Layout: Equatable, Hashable, Codable, Sendable {
    public let windows: [WindowRecord]
    public let capturedAt: Date
    /// The displays when it was saved, so identical serial-less panels can be told
    /// apart by arrangement. Nil in files saved before Phase 8.
    public let displays: [DisplayInfo]?

    public init(windows: [WindowRecord], capturedAt: Date, displays: [DisplayInfo]? = nil) {
        self.windows = windows
        self.capturedAt = capturedAt
        self.displays = displays
    }

    /// Number of distinct apps in the layout.
    public var appCount: Int {
        Set(windows.map(\.bundleID)).count
    }
}
