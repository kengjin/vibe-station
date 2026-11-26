import AppKit
import ApplicationServices
import os
import VibeCore

/// Reads the windows of every app that owns normal windows, through the Accessibility API.
///
/// Apps come from `WindowOwningApps` (window owners, looked up by real process
/// ID), so menu-bar apps with real windows are included. Their popovers and
/// panels are dropped later by `LayoutFilter`, which keeps only `AXStandardWindow`s.
struct AXWindowProvider: WindowProviding {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AXWindowProvider")
    private static let messagingTimeout: Float = 0.3
    private static let fullScreenAttribute = "AXFullScreen"

    func snapshot() throws(WindowReadError) -> [WindowSnapshot] {
        guard AXIsProcessTrusted() else { throw .accessibilityNotGranted }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = WindowOwningApps.current(excluding: ownPID)
        var snapshots: [WindowSnapshot] = []
        var failures: [AXError] = []
        for owner in apps {
            let app = owner.app
            do {
                let appWindows = try windows(of: app, pid: owner.pid)
                Self.log.notice(
                    "\(app.localizedName ?? "app", privacy: .public): \(appWindows.count) window(s)"
                )
                snapshots += appWindows
            } catch {
                failures.append(error.code)
                Self.log
                    .notice("Skipping \(app.localizedName ?? "app", privacy: .public): AX error \(error.code.rawValue)")
            }
        }
        if !apps.isEmpty, failures.count == apps.count, failures.allSatisfy({ $0 == .apiDisabled }) {
            throw .accessibilityNotGranted
        }
        return snapshots
    }

    private func windows(of app: NSRunningApplication, pid: pid_t) throws(AXReadFailure) -> [WindowSnapshot] {
        guard let bundleID = app.bundleIdentifier, let bundleURL = app.bundleURL else { return [] }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
        let windows = try element.elements(kAXWindowsAttribute)
        let name = app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
        return windows.enumerated().compactMap { index, window in
            Self.snapshot(of: window, bundleID: bundleID, appPath: bundleURL.path, appName: name, index: index)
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
            isFullScreen: window.bool(fullScreenAttribute) ?? false
        )
    }
}
