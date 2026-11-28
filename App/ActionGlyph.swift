import AppKit
import SwiftUI
import VibeCore

/// A small picture of what a window action does: a screen outline with the window's
/// new place filled in. Drawn with `SnapCalculator`, so it always matches the real result.
struct ActionGlyph: View {
    let action: WindowAction

    /// The glyph's screen, drawn at a tenth of this size.
    private static let screen = ScreenArea(
        frame: Rect(x: 0, y: 0, width: 220, height: 150),
        visibleFrame: Rect(x: 0, y: 0, width: 220, height: 150)
    )
    /// The window before the action.
    private static let window = Rect(x: 60, y: 40, width: 100, height: 70)
    private static let scale = 0.1
    /// The size every glyph is drawn at.
    static let size = CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
    private static let symbols: [WindowAction: String] = [
        .makeSmaller: "minus.rectangle",
        .makeLarger: "plus.rectangle",
        .restore: "arrow.uturn.backward.square",
        .nextDisplay: "arrow.right.square",
        .previousDisplay: "arrow.left.square",
    ]

    /// The glyph as a template image for menu items, which can't show a `Canvas`.
    /// Rendered once per action and cached.
    @MainActor
    static func menuImage(for action: WindowAction) -> NSImage {
        if let cached = menuImageCache[action] {
            return cached
        }
        let renderer = ImageRenderer(content: ActionGlyph(action: action).foregroundStyle(.black))
        renderer.scale = menuImageScale
        let image = renderer.nsImage ?? NSImage(size: size)
        image.isTemplate = true
        menuImageCache[action] = image
        return image
    }

    @MainActor private static var menuImageCache: [WindowAction: NSImage] = [:]
    private static let menuImageScale: CGFloat = 2

    var body: some View {
        Group {
            if let symbol = Self.symbols[action] {
                Image(systemName: symbol)
                    .font(.system(size: 14))
            } else {
                Canvas { context, _ in draw(in: context) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func draw(in context: GraphicsContext) {
        let outline = Path(roundedRect: cgRect(Self.screen.frame).insetBy(dx: 0.5, dy: 0.5), cornerRadius: 2)
        context.stroke(outline, with: .style(.secondary), lineWidth: 1)
        guard let target = SnapCalculator.target(for: action, window: Self.window, screens: [Self.screen]) else {
            return
        }
        context.fill(Path(cgRect(target).insetBy(dx: 1.5, dy: 1.5)), with: .style(.secondary))
    }

    private func cgRect(_ rect: Rect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
            .applying(CGAffineTransform(scaleX: Self.scale, y: Self.scale))
    }
}
