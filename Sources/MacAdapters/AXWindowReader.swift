import AppKit
import ApplicationServices
import os
import VibeCore

/// A live window: its Accessibility element, owner process and snapshot.
struct AXWindowEntry {
    let element: AXUIElement
    let pid: pid_t
    let snapshot: WindowSnapshot
}

/// Reads every window of every window-owning app. Shared by `AXWindowProvider`
/// (snapshots only) and `AXWindowRestorer` (snapshots plus elements to move).
enum AXWindowReader {
    private static let log = AppLog(category: "AXWindowProvider")
    private static let messagingTimeout: Float = 0.3
    private static let fullScreenAttribute = "AXFullScreen"

    static func readAll() throws(WindowReadError) -> [AXWindowEntry] {
        guard AXIsProcessTrusted() else { throw .accessibilityNotGranted }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = WindowOwningApps.current(excluding: ownPID)
        var entries: [AXWindowEntry] = []
        var failures: [AXError] = []
        for owner in apps {
            let app = owner.app
            do {
                let appEntries = try windowEntries(of: owner)
                log.debug("\(app.localizedName ?? "app"): \(appEntries.count) window(s)")
                entries += appEntries
            } catch {
                failures.append(error.code)
                log.debug("Skipping \(app.localizedName ?? "app"): AX error \(error.code.rawValue)")
            }
        }
        if !failures.isEmpty {
            let codes = Set(failures.map { String($0.rawValue) }).sorted().joined(separator: ", ")
            log.notice("\(failures.count) of \(apps.count) apps refused Accessibility calls (AX \(codes))")
        }
        if !apps.isEmpty, failures.count == apps.count, failures.allSatisfy({ $0 == .apiDisabled }) {
            // The process is still trusted (checked above), so this is the locked or sleeping
            // session refusing calls, not a withdrawn permission.
            throw .readFailed("Every app refused Accessibility calls; the screen may be locked or asleep")
        }
        return entries
    }

    private static func windowEntries(of owner: WindowOwningApp) throws(AXReadFailure) -> [AXWindowEntry] {
        let app = owner.app
        let pid = owner.pid
        guard let identity = AppIdentity(app) else { return [] }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        let windows = try element.elements(kAXWindowsAttribute)
        return windows.enumerated().compactMap { index, window -> AXWindowEntry? in
            let info = snapshot(
                of: window, bundleID: identity.bundleID, appPath: identity.path, appName: identity.name, index: index
            )
            return info.map { AXWindowEntry(element: window, pid: pid, snapshot: $0) }
        }
    }

    private static func snapshot(
        of window: AXUIElement,
        bundleID: String,
        appPath: String,
        appName: String,
        index: Int
    ) -> WindowSnapshot? {
        guard let origin = window.point(kAXPositionAttribute),
              let size = window.size(kAXSizeAttribute) else { return nil }
        return WindowSnapshot(
            bundleID: bundleID,
            appPath: appPath,
            appName: appName,
            title: window.string(kAXTitleAttribute) ?? "",
            indexInApp: index,
            frame: Rect(x: origin.x, y: origin.y, width: size.width, height: size.height),
            subrole: window.string(kAXSubroleAttribute),
            isMinimized: window.bool(kAXMinimizedAttribute) ?? false,
            isFullScreen: window.bool(fullScreenAttribute) ?? false,
            windowID: PrivateSpacesAPI.windowID(of: window)
        )
    }
}
