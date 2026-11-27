/// Reads desktops (Spaces) and the windows on desktops that aren't showing.
///
/// macOS has no public API for this, so the adapter uses private window-server
/// calls. It returns nil whenever they're unavailable or fail, and callers then
/// behave as if Spaces support were off.
public protocol SpacesProviding: Sendable {
    func snapshot() -> SpaceSnapshot?
}
