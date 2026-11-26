import Foundation

/// A rectangle in screen points.
///
/// Global frames use the CoreGraphics / Accessibility convention: origin at
/// the top-left of the primary display, y growing downwards. Both
/// `CGDisplayBounds` and the AX position attribute use this space, so no
/// flipping is needed between displays and windows. (Only `NSScreen` uses a
/// bottom-left origin, and VibeCore never sees it.)
///
/// VibeCore keeps its own type so the core stays free of CoreGraphics and its
/// JSON shape stays explicit.
public struct Rect: Equatable, Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}
