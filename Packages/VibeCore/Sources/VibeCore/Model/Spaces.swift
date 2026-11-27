import Foundation

/// The desktops (Spaces) of one display, in Mission Control order.
public struct DisplaySpaces: Equatable, Sendable {
    /// `DisplayInfo.uuid` of the display, or nil when "Displays have separate
    /// Spaces" is off and every display shares one list.
    public let displayUUID: String?
    /// User desktops only; full-screen app Spaces are left out.
    public let spaceIDs: [UInt64]
    public let currentSpaceID: UInt64

    public init(displayUUID: String?, spaceIDs: [UInt64], currentSpaceID: UInt64) {
        self.displayUUID = displayUUID
        self.spaceIDs = spaceIDs
        self.currentSpaceID = currentSpaceID
    }
}

/// A window on a desktop that isn't showing. Accessibility can't see these,
/// so they come from the window server, without a title.
public struct OffSpaceWindow: Equatable, Sendable {
    public let windowID: UInt32
    public let bundleID: String
    public let appPath: String
    public let appName: String
    public let frame: Rect
    public let spaceID: UInt64

    public init(windowID: UInt32, bundleID: String, appPath: String, appName: String, frame: Rect, spaceID: UInt64) {
        self.windowID = windowID
        self.bundleID = bundleID
        self.appPath = appPath
        self.appName = appName
        self.frame = frame
        self.spaceID = spaceID
    }
}

/// Every display's desktops, and the windows on desktops that aren't showing.
public struct SpaceSnapshot: Equatable, Sendable {
    public let displays: [DisplaySpaces]
    public let offSpaceWindows: [OffSpaceWindow]

    public init(displays: [DisplaySpaces], offSpaceWindows: [OffSpaceWindow]) {
        self.displays = displays
        self.offSpaceWindows = offSpaceWindows
    }

    /// Desktop number (1 = first) of a Space within its display.
    public func index(of spaceID: UInt64) -> Int? {
        for display in displays {
            if let position = display.spaceIDs.firstIndex(of: spaceID) {
                return position + 1
            }
        }
        return nil
    }

    /// The desktop number `display` is showing now.
    public func currentIndex(for display: DisplayInfo) -> Int? {
        let spaces = displays.first { $0.displayUUID == display.uuid } ?? displays.first { $0.displayUUID == nil }
        return spaces.flatMap { index(of: $0.currentSpaceID) }
    }
}
