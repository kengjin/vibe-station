import Foundation

/// Stores locations as a versioned JSON file, with one `.bak` copy of the previous version.
public struct JSONLocationRepository: LocationRepository {
    /// The only schema this app writes. Newer files are refused, not overwritten.
    public static let schemaVersion = 1

    private static let directoryName = "VibeStation"
    private static let fileName = "locations.json"
    private static let backupSuffix = ".bak"

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/VibeStation/locations.json`.
    public static func defaultFileURL() throws(StoreError) -> URL {
        let support: URL
        do {
            support = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        } catch {
            throw .unreadable(error.localizedDescription)
        }
        return support
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    public func load() throws(StoreError) -> [Location] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try readData()
        return try decodeLocations(from: data)
    }

    public func save(_ locations: [Location]) throws(StoreError) {
        try Self.validate(locations)
        let data = try encode(locations)
        try ensureParentDirectory()
        try backupExistingFile()
        do {
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            throw .unwritable(error.localizedDescription)
        }
    }

    // MARK: - Reading

    private func readData() throws(StoreError) -> Data {
        do {
            return try Data(contentsOf: fileURL)
        } catch {
            throw .unreadable(error.localizedDescription)
        }
    }

    private func decodeLocations(from data: Data) throws(StoreError) -> [Location] {
        let probe = try decodeVersion(from: data)
        guard probe.schemaVersion <= Self.schemaVersion else {
            throw .unsupportedVersion(probe.schemaVersion)
        }
        let envelope = try decodeEnvelope(from: data)
        try Self.validate(envelope.locations)
        return envelope.locations
    }

    private func decodeVersion(from data: Data) throws(StoreError) -> VersionProbe {
        do {
            return try Self.makeDecoder().decode(VersionProbe.self, from: data)
        } catch {
            throw .corrupt(String(describing: error))
        }
    }

    private func decodeEnvelope(from data: Data) throws(StoreError) -> Envelope {
        do {
            return try Self.makeDecoder().decode(Envelope.self, from: data)
        } catch {
            throw .corrupt(String(describing: error))
        }
    }

    // MARK: - Writing

    private func encode(_ locations: [Location]) throws(StoreError) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            return try encoder.encode(Envelope(schemaVersion: Self.schemaVersion, locations: locations))
        } catch {
            throw .unwritable(error.localizedDescription)
        }
    }

    private func ensureParentDirectory() throws(StoreError) {
        let directory = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw .unwritable(error.localizedDescription)
        }
    }

    /// Copies the current file to `<name>.bak`, replacing any earlier backup.
    private func backupExistingFile() throws(StoreError) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else { return }
        let backupURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent(fileURL.lastPathComponent + Self.backupSuffix)
        do {
            if manager.fileExists(atPath: backupURL.path) {
                try manager.removeItem(at: backupURL)
            }
            try manager.copyItem(at: fileURL, to: backupURL)
        } catch {
            throw .unwritable(error.localizedDescription)
        }
    }

    // MARK: - Validation and coding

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

/// The on-disk shape: `{"schemaVersion": 1, "locations": [...]}`.
private struct Envelope: Codable, Sendable {
    let schemaVersion: Int
    let locations: [Location]
}

/// Reads only the version, so newer files are reported as unsupported
/// rather than as corrupt.
private struct VersionProbe: Decodable, Sendable {
    let schemaVersion: Int
}
