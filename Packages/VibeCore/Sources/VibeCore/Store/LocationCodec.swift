import Foundation

/// The JSON format for saved locations, shared by the store and export/import:
/// `{"schemaVersion": 1, "locations": [...]}`.
public enum LocationCodec {
    /// The only schema this app writes. Newer files are refused, not overwritten.
    public static let schemaVersion = 1

    public static func encode(_ locations: [Location]) throws(StoreError) -> Data {
        try validate(locations)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            return try encoder.encode(Envelope(schemaVersion: schemaVersion, locations: locations))
        } catch {
            throw .unwritable(error.localizedDescription)
        }
    }

    /// Decodes and validates. Names are re-validated by `Location`'s decoder.
    public static func decode(_ data: Data) throws(StoreError) -> [Location] {
        let probe: VersionProbe
        do {
            probe = try makeDecoder().decode(VersionProbe.self, from: data)
        } catch {
            throw .corrupt(String(describing: error))
        }
        guard probe.schemaVersion <= schemaVersion else { throw .unsupportedVersion(probe.schemaVersion) }
        let envelope: Envelope
        do {
            envelope = try makeDecoder().decode(Envelope.self, from: data)
        } catch {
            throw .corrupt(String(describing: error))
        }
        try validate(envelope.locations)
        return envelope.locations
    }

    private static func validate(_ locations: [Location]) throws(StoreError) {
        guard Set(locations.map(\.id)).count == locations.count else {
            throw .corrupt("Two locations share the same id.")
        }
        guard Set(locations.map(\.fingerprint)).count == locations.count else {
            throw .corrupt("Two locations share the same display set.")
        }
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private struct Envelope: Codable, Sendable {
    let schemaVersion: Int
    let locations: [Location]
}

/// Reads only the version, so newer files are reported as unsupported rather than as corrupt.
private struct VersionProbe: Decodable, Sendable {
    let schemaVersion: Int
}
