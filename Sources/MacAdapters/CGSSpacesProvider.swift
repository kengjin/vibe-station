import AppKit
import CoreGraphics
import os
import VibeCore

/// Reads desktops and off-desktop windows through `PrivateSpacesAPI`.
/// Every malformed or missing value is skipped; a failure returns nil.
struct CGSSpacesProvider: SpacesProviding {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "Spaces")
    private static let userSpaceType = 0
    private static let normalWindowLayer = 0
    private static let sharedDisplayIdentifier = "Main"

    /// Logged once per launch, so a report of Spaces misbehaving names the macOS it ran on.
    private static let firstUse: Void = {
        let version = ProcessInfo.processInfo.operatingSystemVersionString
        log.notice("Using private Spaces calls on macOS \(version, privacy: .public)")
    }()

    func snapshot() -> SpaceSnapshot? {
        _ = Self.firstUse
        guard PrivateSpacesAPI.isAvailable, let connection = PrivateSpacesAPI.connection(),
              let raw = PrivateSpacesAPI.managedDisplaySpaces(connection)
        else {
            Self.log.error("Spaces API unavailable; treating Spaces support as off")
            return nil
        }
        let displays = raw.compactMap(Self.displaySpaces)
        guard !displays.isEmpty else { return nil }
        let current = Set(displays.map(\.currentSpaceID))
        let userSpaces = Set(displays.flatMap(\.spaceIDs))
        let offSpace = Self.windowsOffScreen(connection: connection, userSpaces: userSpaces, current: current)
        return SpaceSnapshot(displays: displays, offSpaceWindows: offSpace)
    }

    private static func displaySpaces(_ entry: [String: Any]) -> DisplaySpaces? {
        guard let identifier = entry["Display Identifier"] as? String,
              let spaces = entry["Spaces"] as? [[String: Any]],
              let current = (entry["Current Space"] as? [String: Any]).flatMap(spaceID) else { return nil }
        let userSpaces = spaces
            .filter { ($0["type"] as? Int) == userSpaceType }
            .compactMap(spaceID)
        let uuid = identifier == sharedDisplayIdentifier ? nil : identifier.uppercased()
        return DisplaySpaces(displayUUID: uuid, spaceIDs: userSpaces, currentSpaceID: current)
    }

    private static func spaceID(_ space: [String: Any]) -> UInt64? {
        (space["ManagedSpaceID"] as? NSNumber)?.uint64Value
    }

    /// Normal app windows that are on exactly one user desktop, and not one that's showing.
    private static func windowsOffScreen(
        connection: PrivateSpacesAPI.ConnectionID,
        userSpaces: Set<UInt64>,
        current: Set<UInt64>
    ) -> [OffSpaceWindow] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var identities: [pid_t: AppIdentity?] = [:]
        return info.compactMap { window -> OffSpaceWindow? in
            guard window[kCGWindowLayer as String] as? Int == normalWindowLayer,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid > 0, pid != ownPID,
                  let number = window[kCGWindowNumber as String] as? NSNumber,
                  let boundsInfo = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let spaces = PrivateSpacesAPI.spaces(forWindow: number.uint32Value, connection: connection),
                  spaces.count == 1, let space = spaces.first,
                  userSpaces.contains(space), !current.contains(space) else { return nil }
            let identity = identities[pid] ?? NSRunningApplication(processIdentifier: pid).flatMap(AppIdentity.init)
            identities[pid] = identity
            guard let identity else { return nil }
            return OffSpaceWindow(
                windowID: number.uint32Value, bundleID: identity.bundleID, appPath: identity.path,
                appName: identity.name,
                frame: Rect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height),
                spaceID: space
            )
        }
    }
}

/// Calls `onChange` when the user switches desktop.
@MainActor
final class SpaceChangeObserver {
    private let onChange: @MainActor () -> Void
    private var token: (any NSObjectProtocol)?

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard token == nil else { return }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange() }
        }
    }

    func stop() {
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        token = nil
    }

    isolated deinit {
        stop()
    }
}
