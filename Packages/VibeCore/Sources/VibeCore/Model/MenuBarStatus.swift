import Foundation

/// Immutable snapshot of what the menu bar shows.
public struct MenuBarStatus: Equatable, Sendable {
    public let locationName: String?

    public init(locationName: String?) {
        self.locationName = locationName
    }

    /// True when a non-blank location name is present.
    public var hasLocation: Bool {
        trimmedLocationName != nil
    }

    /// Text shown next to the menu bar icon.
    public var title: String {
        trimmedLocationName ?? "No location"
    }

    public static let initial = MenuBarStatus(locationName: nil)

    /// The location name with surrounding whitespace removed, or nil when blank.
    private var trimmedLocationName: String? {
        guard let name = locationName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty
        else {
            return nil
        }
        return name
    }
}
