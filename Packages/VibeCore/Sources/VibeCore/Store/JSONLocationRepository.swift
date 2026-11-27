import Foundation

/// Stores locations as a versioned JSON file, with one `.bak` copy of the previous version.
public struct JSONLocationRepository: LocationRepository {
    public static let schemaVersion = LocationCodec.schemaVersion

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
        return try LocationCodec.decode(readData())
    }

    public func save(_ locations: [Location]) throws(StoreError) {
        let data = try LocationCodec.encode(locations)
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

    // MARK: - Writing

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
}
