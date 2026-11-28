import AppKit
import VibeCore

/// Shows where a dragged window will snap.
@MainActor
protocol FootprintPresenting: AnyObject {
    func show(_ frame: Rect, animated: Bool)
    func hide()
}

/// A translucent rounded rectangle in a borderless panel that never takes focus or clicks.
/// One panel is made on first use and reused.
@MainActor
final class FootprintOverlay: FootprintPresenting {
    private static let cornerRadius: CGFloat = 12
    private static let borderWidth: CGFloat = 2
    private static let fillAlpha: CGFloat = 0.2
    private static let borderAlpha: CGFloat = 0.6
    private static let animationDuration: TimeInterval = 0.15

    private var panel: NSPanel?

    func show(_ frame: Rect, animated: Bool) {
        let panel = panel ?? makePanel()
        self.panel = panel
        let target = ScreenCoordinates.appKit(frame)
        if animated, panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.animationDuration
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = makeFootprintView()
        return panel
    }

    private func makeFootprintView() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = Self.cornerRadius
        view.layer?.borderWidth = Self.borderWidth
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(Self.fillAlpha).cgColor
        view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(Self.borderAlpha).cgColor
        return view
    }
}

/// macOS's own tiling by dragging to the screen edges or the menu bar, which fights snap areas.
enum SystemEdgeTiling {
    private static let domain = "com.apple.WindowManager"
    /// "Drag windows to screen edges to tile" and "Drag windows to menu bar to fill screen".
    private static let keys = ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag"]
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")

    /// True if either is on. Both default to on in macOS 15.
    static var isOn: Bool {
        let defaults = UserDefaults(suiteName: domain)
        return keys.contains { defaults?.object(forKey: $0) as? Bool ?? true }
    }
}
