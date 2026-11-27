import Foundation

/// Identity of a location: the set of connected displays.
///
/// Order, position and resolution don't matter, only which physical displays
/// are present. Closing the lid (clamshell) removes the built-in display, so
/// that is a different location.
public struct LocationFingerprint: Hashable, Codable, Sendable {
    /// Sorted, de-duplicated display keys.
    public let displayKeys: [String]

    public init(displays: [DisplayInfo]) {
        displayKeys = Array(Set(displays.map(\.key))).sorted()
    }

    /// A single string form, handy for logs and file names.
    public var id: String {
        displayKeys.joined(separator: "+")
    }

    public var displayCount: Int {
        displayKeys.count
    }

    /// The keys with each serial-less display's UUID part replaced by a wildcard,
    /// sorted, duplicates kept. Two identical panels without serial numbers can get
    /// new UUIDs (another port or dock), but keep these.
    public var looseKeys: [String] {
        displayKeys.map(DisplayInfo.looseKey(forKey:)).sorted()
    }

    private enum CodingKeys: String, CodingKey {
        case displayKeys
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let keys = try container.decode([String].self, forKey: .displayKeys)
        guard !keys.isEmpty, keys.allSatisfy({ !$0.isEmpty }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .displayKeys,
                in: container,
                debugDescription: "A location fingerprint needs at least one non-empty display key."
            )
        }
        displayKeys = Array(Set(keys)).sorted()
    }
}
