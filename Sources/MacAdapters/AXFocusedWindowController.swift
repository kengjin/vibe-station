import AppKit
import ApplicationServices
import os
import VibeCore

/// Finds the focused window of the frontmost app through Accessibility.
struct AXFocusedWindowController: FocusedWindowControlling {
    func focusedWindow() throws(WindowReadError) -> (any FocusedWindowHandle)? {
        guard AXIsProcessTrusted() else { throw .accessibilityNotGranted }
        // Setting a timeout on the system-wide element would change it for every element in
        // this process (restores included), so only the app and window elements get one.
        var pid: pid_t = 0
        guard let focusedApp = AXUIElementCreateSystemWide().element(kAXFocusedApplicationAttribute),
              AXUIElementGetPid(focusedApp, &pid) == .success else { return nil }
        let app = AXWindowHandles.application(pid)
        guard let element = app.element(kAXFocusedWindowAttribute) else { return nil }
        return AXWindowHandles.handle(for: element, app: app, pid: pid)
    }
}

/// Finds the window under the cursor through Accessibility, for snap areas.
struct AXWindowLocator: WindowLocating {
    func window(at point: Point) throws(WindowReadError) -> (any FocusedWindowHandle)? {
        guard AXIsProcessTrusted() else { throw .accessibilityNotGranted }
        var hit: AXUIElement?
        let code = AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit
        )
        var pid: pid_t = 0
        guard code == .success, let hit, AXUIElementGetPid(hit, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let isWindow = hit.string(kAXRoleAttribute) == kAXWindowRole
        guard let element = isWindow ? hit : hit.element(kAXWindowAttribute),
              element.string(kAXSubroleAttribute) == kAXStandardWindowSubrole else { return nil }
        return AXWindowHandles.handle(for: element, app: AXWindowHandles.application(pid), pid: pid)
    }
}

/// Builds handles shared by the focused-window and window-at-point lookups.
enum AXWindowHandles {
    private static let messagingTimeout: Float = 0.3
    private static let fullScreenAttribute = "AXFullScreen"

    /// An app element with a short timeout, so a hung app can't stall a window action.
    static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        return app
    }

    static func handle(for element: AXUIElement, app: AXUIElement, pid: pid_t) -> AXFocusedWindowHandle? {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let frame = AXFrameWriter.frame(of: element) else { return nil }
        let window = FocusedWindow(
            id: PrivateSpacesAPI.windowID(of: element),
            bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "",
            frame: frame,
            isResizable: element.isSettable(kAXSizeAttribute),
            isFullScreen: element.bool(fullScreenAttribute) ?? false
        )
        return AXFocusedWindowHandle(window: window, element: element, app: app)
    }
}

/// A window's element, read once.
///
/// `@unchecked Sendable` is safe because every stored property is immutable after
/// `init`, and callers use a handle from one detached task at a time.
final class AXFocusedWindowHandle: FocusedWindowHandle, @unchecked Sendable {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "WindowActions")

    let window: FocusedWindow
    private let element: AXUIElement
    private let app: AXUIElement

    init(window: FocusedWindow, element: AXUIElement, app: AXUIElement) {
        self.window = window
        self.element = element
        self.app = app
    }

    func setFrame(_ target: Rect) -> MoveOutcome {
        let restore = AXFrameWriter.suspendEnhancedUI(of: app)
        defer { restore() }
        if let error = AXFrameWriter.setFrame(target, on: element) {
            Self.log.notice("Window action failed for \(self.window.bundleID, privacy: .public): AX \(error.rawValue)")
            return .failed("Accessibility error \(error.rawValue)")
        }
        return AXFrameWriter.verify(element, target: target)
    }

    func currentFrame() -> Rect? {
        AXFrameWriter.frame(of: element)
    }
}

/// `NSScreen` frames converted to AX (top-left origin) coordinates.
struct NSScreenAreaProvider: ScreenAreaProviding {
    func screenAreas() -> [ScreenArea] {
        NSScreen.screens.map { screen in
            ScreenArea(
                frame: ScreenCoordinates.ax(screen.frame),
                visibleFrame: ScreenCoordinates.ax(screen.visibleFrame)
            )
        }
    }
}

/// Converts between AppKit (bottom-left origin) and AX (top-left origin) coordinates.
/// AX y runs down from the top of the primary screen, the one with the menu bar.
@MainActor
enum ScreenCoordinates {
    private static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    static func ax(_ rect: NSRect) -> Rect {
        Rect(x: rect.origin.x, y: primaryHeight - rect.origin.y - rect.height, width: rect.width, height: rect.height)
    }

    static func ax(_ point: NSPoint) -> Point {
        Point(x: point.x, y: primaryHeight - point.y)
    }

    static func appKit(_ rect: Rect) -> NSRect {
        NSRect(x: rect.x, y: primaryHeight - rect.y - rect.height, width: rect.width, height: rect.height)
    }
}
