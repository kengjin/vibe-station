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
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AXWindowProvider")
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
                log.notice("\(app.localizedName ?? "app", privacy: .public): \(appEntries.count) window(s)")
                entries += appEntries
            } catch {
                failures.append(error.code)
                log.notice("Skipping \(app.localizedName ?? "app", privacy: .public): AX error \(error.code.rawValue)")
            }
        }
        if !apps.isEmpty, failures.count == apps.count, failures.allSatisfy({ $0 == .apiDisabled }) {
            throw .accessibilityNotGranted
        }
        return entries
    }

    private static func windowEntries(of owner: WindowOwningApp) throws(AXReadFailure) -> [AXWindowEntry] {
        let app = owner.app
        let pid = owner.pid
        guard let bundleID = app.bundleIdentifier, let bundleURL = app.bundleURL else { return [] }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        let windows = try element.elements(kAXWindowsAttribute)
        let name = app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
        return windows.enumerated().compactMap { index, window -> AXWindowEntry? in
            let info = snapshot(of: window, bundleID: bundleID, appPath: bundleURL.path, appName: name, index: index)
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
