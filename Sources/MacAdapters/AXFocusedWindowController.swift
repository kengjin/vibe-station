import AppKit
import ApplicationServices
import os
import VibeCore

/// Finds the focused window of the frontmost app through Accessibility.
struct AXFocusedWindowController: FocusedWindowControlling {
    private static let messagingTimeout: Float = 0.3
    private static let fullScreenAttribute = "AXFullScreen"

    func focusedWindow() throws(WindowReadError) -> (any FocusedWindowHandle)? {
        guard AXIsProcessTrusted() else { throw .accessibilityNotGranted }
        // Setting a timeout on the system-wide element would change it for every element in
        // this process (restores included), so only the app and window elements get one.
        var pid: pid_t = 0
        guard let focusedApp = AXUIElementCreateSystemWide().element(kAXFocusedApplicationAttribute),
              AXUIElementGetPid(focusedApp, &pid) == .success else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        guard let element = app.element(kAXFocusedWindowAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
        guard let frame = AXFrameWriter.frame(of: element) else { return nil }
        let window = FocusedWindow(
            id: PrivateSpacesAPI.windowID(of: element),
            bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "",
            frame: frame,
            isResizable: element.isSettable(kAXSizeAttribute),
            isFullScreen: element.bool(Self.fullScreenAttribute) ?? false
        )
        return AXFocusedWindowHandle(window: window, element: element, app: app)
    }
}

/// The focused window's element, read once.
///
/// `@unchecked Sendable` is safe because every stored property is immutable after
/// `init`, and the runner uses a handle from one detached task at a time.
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
}

/// `NSScreen` frames converted to AX (top-left origin) coordinates.
struct NSScreenAreaProvider: ScreenAreaProviding {
    func screenAreas() -> [ScreenArea] {
        // AX y runs down from the top of the primary screen (the one with the menu bar).
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        return NSScreen.screens.map { screen in
            ScreenArea(
                frame: Self.flipped(screen.frame, primaryHeight: primaryHeight),
                visibleFrame: Self.flipped(screen.visibleFrame, primaryHeight: primaryHeight)
            )
        }
    }

    private static func flipped(_ rect: NSRect, primaryHeight: CGFloat) -> Rect {
        Rect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }
}
