import AppKit
import CoreGraphics

/// An app that owns windows, with the window server's process ID for it.
///
/// Always use `pid`, never `app.processIdentifier`: for the stale entries
/// described below, `NSRunningApplication` reports -1 even when it was looked
/// up by the real process ID.
struct WindowOwningApp {
    let pid: pid_t
    let app: NSRunningApplication
}

/// Finds the apps that currently own normal windows.
///
/// Starts from the window server's list (any Space) rather than
/// `NSWorkspace.runningApplications`, because that list can hold stale
/// entries with process ID -1 (seen with Device Hub and TextEdit), which makes
/// Accessibility reads fail with "invalid UI element". Looking each app up by
/// the window owner's real process ID avoids that, and it also means we only
/// query apps that actually have windows.
///
/// Reading owner process IDs needs no Screen Recording permission (only window
/// titles do, and those come from Accessibility instead).
enum WindowOwningApps {
    /// Layer 0 holds normal app windows; menus, the Dock and overlays use other layers.
    private static let normalWindowLayer = 0

    static func current(excluding excludedPID: pid_t) -> [WindowOwningApp] {
        ownerPIDs(excluding: excludedPID)
            .sorted()
            .compactMap { pid in
                NSRunningApplication(processIdentifier: pid).map { WindowOwningApp(pid: pid, app: $0) }
            }
            .filter { owner in
                owner.app.activationPolicy != .prohibited
                    && owner.app.bundleIdentifier != nil && owner.app.bundleURL != nil
            }
    }

    private static func ownerPIDs(excluding excludedPID: pid_t) -> Set<pid_t> {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let pids = info.compactMap { window -> pid_t? in
            guard window[kCGWindowLayer as String] as? Int == normalWindowLayer,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  pid > 0, pid != excludedPID else { return nil }
            return pid
        }
        return Set(pids)
    }
}
