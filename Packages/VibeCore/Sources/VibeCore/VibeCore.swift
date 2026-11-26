/// Namespace for Vibe Station's shared constants.
///
/// VibeCore is pure logic: models, matching, geometry and persistence.
/// It must not import AppKit or ApplicationServices. OS access goes through
/// the protocols in `Ports/`, and their adapters live in the app target.
public enum VibeCore {
    public static let version = "0.1.0"
    public static let appName = "Vibe Station"
    /// The app's own bundle ID, so it never saves, moves or launches itself.
    public static let bundleID = "dev.vibestation.VibeStation"
}
