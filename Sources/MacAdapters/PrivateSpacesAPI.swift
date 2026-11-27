import ApplicationServices
import CoreGraphics
import Darwin

/// Private window-server and Accessibility functions, looked up at run time.
///
/// Each is resolved with `dlsym`, so a macOS update that removes one makes it
/// nil (and Spaces support switches itself off) instead of crashing at launch.
/// All three are read-only and are used the same way by tools like yabai and AltTab.
enum PrivateSpacesAPI {
    typealias ConnectionID = Int32
    /// kCGSAllSpacesMask: current, other and full-screen Spaces.
    static let allSpacesMask: Int32 = 0x7

    private typealias MainConnectionFunction = @convention(c) () -> ConnectionID
    private typealias CopyDisplaySpacesFunction = @convention(c) (ConnectionID) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindowsFunction = @convention(c) (ConnectionID, Int32, CFArray)
        -> Unmanaged<CFArray>?
    private typealias GetWindowFunction = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static func lookup<T>(_ name: String, as _: T.Type) -> T? {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT: search loaded images
        guard let symbol = dlsym(defaultHandle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private static let mainConnection = lookup("CGSMainConnectionID", as: MainConnectionFunction.self)
    private static let copyDisplaySpaces = lookup("CGSCopyManagedDisplaySpaces", as: CopyDisplaySpacesFunction.self)
    private static let copySpacesForWindows = lookup(
        "CGSCopySpacesForWindows", as: CopySpacesForWindowsFunction.self
    )
    private static let getWindow = lookup("_AXUIElementGetWindow", as: GetWindowFunction.self)

    static var isAvailable: Bool {
        mainConnection != nil && copyDisplaySpaces != nil && copySpacesForWindows != nil
    }

    static func connection() -> ConnectionID? {
        mainConnection?()
    }

    /// One dictionary per display: "Display Identifier", "Current Space", "Spaces".
    static func managedDisplaySpaces(_ connection: ConnectionID) -> [[String: Any]]? {
        copyDisplaySpaces?(connection)?.takeRetainedValue() as? [[String: Any]]
    }

    /// The Space IDs a window is on (more than one for windows shown on all desktops).
    static func spaces(forWindow windowID: CGWindowID, connection: ConnectionID) -> [UInt64]? {
        let ids = [NSNumber(value: windowID)] as CFArray
        let result = copySpacesForWindows?(connection, allSpacesMask, ids)?.takeRetainedValue()
        return (result as? [NSNumber])?.map(\.uint64Value)
    }

    /// The window server's ID for an Accessibility window element.
    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var windowID: CGWindowID = 0
        return getWindow(element, &windowID) == .success && windowID != 0 ? windowID : nil
    }
}
