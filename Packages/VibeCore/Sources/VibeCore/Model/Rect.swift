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

    /// Largest coordinate or size accepted, in points. Even six 6K displays side by side span
    /// under 20,000 points; this only rules out damaged or hostile values.
    public static let maxPlausibleCoordinate = 50000.0
    /// Largest relative value accepted. Windows can hang off a display's edge,
    /// so relative frames may leave 0…1, but not by this much.
    public static let maxPlausibleRelative = 10.0

    /// A window frame that's safe to hand to Accessibility: finite, a positive
    /// size, and within `maxPlausibleCoordinate`.
    public var isPlausibleFrame: Bool {
        isPlausible(limit: Self.maxPlausibleCoordinate)
    }

    /// The same check for a frame in fractions of a display.
    public var isPlausibleRelativeFrame: Bool {
        isPlausible(limit: Self.maxPlausibleRelative)
    }

    private func isPlausible(limit: Double) -> Bool {
        let values = [x, y, width, height]
        return values.allSatisfy(\.isFinite)
            && width > 0 && height > 0
            && values.allSatisfy { abs($0) <= limit }
    }
}
