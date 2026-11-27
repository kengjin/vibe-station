import Foundation

public enum LocationError: Error, Equatable, Sendable {
    case emptyName
    case nameTooLong(limit: Int)
}

/// A named place, identified by its set of displays, with its saved window layouts.
public struct Location: Identifiable, Equatable, Hashable, Codable, Sendable {
    public static let maxNameLength = 40

    public let id: UUID
    public let name: String
    public let fingerprint: LocationFingerprint
    public let createdAt: Date
    /// Last auto-saved layout.
    public let layout: Layout?
    /// Layout saved with "Save layout now". Restore uses the newer of the two.
    public let pinnedLayout: Layout?

    private init(
        id: UUID,
        name: String,
        fingerprint: LocationFingerprint,
        createdAt: Date,
        layout: Layout? = nil,
        pinnedLayout: Layout? = nil
    ) {
        self.id = id
        self.name = name
        self.fingerprint = fingerprint
        self.createdAt = createdAt
        self.layout = layout
        self.pinnedLayout = pinnedLayout
    }

    /// The layout to restore: whichever was saved last, the auto-saved one or
    /// the one from "Save layout now". On a tie, the manual save wins.
    public var preferredLayout: Layout? {
        guard let pinnedLayout, let layout else { return pinnedLayout ?? layout }
        return layout.capturedAt > pinnedLayout.capturedAt ? layout : pinnedLayout
    }

    /// Creates a location with a validated name.
    public static func make(
        id: UUID = UUID(),
        name: String,
        fingerprint: LocationFingerprint,
        createdAt: Date = Date()
    ) throws(LocationError) -> Location {
        try Location(id: id, name: validatedName(name), fingerprint: fingerprint, createdAt: createdAt)
    }

    /// Returns a copy with a new, validated name.
    public func renamed(to newName: String) throws(LocationError) -> Location {
        try Location(
            id: id,
            name: Self.validatedName(newName),
            fingerprint: fingerprint,
            createdAt: createdAt,
            layout: layout,
            pinnedLayout: pinnedLayout
        )
    }

    /// Returns a copy with a new pinned ("Save layout now") layout.
    public func withPinnedLayout(_ newLayout: Layout?) -> Location {
        Location(
            id: id,
            name: name,
            fingerprint: fingerprint,
            createdAt: createdAt,
            layout: layout,
            pinnedLayout: newLayout
        )
    }

    /// Returns a copy with a new auto-saved layout.
    public func withLayout(_ newLayout: Layout?) -> Location {
        Location(
            id: id,
            name: name,
            fingerprint: fingerprint,
            createdAt: createdAt,
            layout: newLayout,
            pinnedLayout: pinnedLayout
        )
    }

    /// Returns a copy with a different id, used when an import's id clashes with another location.
    public func withID(_ newID: UUID) -> Location {
        Location(
            id: newID,
            name: name,
            fingerprint: fingerprint,
            createdAt: createdAt,
            layout: layout,
            pinnedLayout: pinnedLayout
        )
    }

    private static func validatedName(_ raw: String) throws(LocationError) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .emptyName }
        guard name.count <= maxNameLength else { throw .nameTooLong(limit: maxNameLength) }
        return name
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, fingerprint, createdAt, layout, pinnedLayout
    }

    /// Decoding re-validates the name, so a hand-edited or imported file can't
    /// smuggle in a blank or oversized one.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawName = try container.decode(String.self, forKey: .name)
        do {
            name = try Self.validatedName(rawName)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .name,
                in: container,
                debugDescription: "Invalid location name: \(error)"
            )
        }
        id = try container.decode(UUID.self, forKey: .id)
        fingerprint = try container.decode(LocationFingerprint.self, forKey: .fingerprint)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        // Optional so files written before Phase 2 still load.
        layout = try container.decodeIfPresent(Layout.self, forKey: .layout)
        pinnedLayout = try container.decodeIfPresent(Layout.self, forKey: .pinnedLayout)
    }
}

/// Finds the saved location for the current set of displays.
public enum LocationMatcher {
    /// Exact match on the fingerprint. Arrangement-based fuzzy matching for
    /// identical serial-less panels comes in Phase 8.
    public static func match(_ fingerprint: LocationFingerprint, in locations: [Location]) -> Location? {
        locations.first { $0.fingerprint == fingerprint }
    }
}
