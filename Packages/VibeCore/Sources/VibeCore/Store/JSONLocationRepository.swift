import Foundation

/// Stores locations as a versioned JSON file, with one `.bak` copy of the previous version.
public struct JSONLocationRepository: LocationRepository {
    public static let schemaVersion = LocationCodec.schemaVersion

    private static let directoryName = "VibeStation"
    private static let fileName = "locations.json"
    private static let backupSuffix = ".bak"
    private static let temporarySuffix = ".tmp"
    private static let unreadableSuffix = ".unreadable-"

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

    /// Copies the current file to `<name>.bak`. The copy is made first and then
    /// swapped in, so a failed copy never loses the previous backup.
    private func backupExistingFile() throws(StoreError) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else { return }
        let backupURL = sibling(Self.backupSuffix)
        let temporaryURL = sibling(Self.backupSuffix + Self.temporarySuffix)
        do {
            if manager.fileExists(atPath: temporaryURL.path) {
                try manager.removeItem(at: temporaryURL)
            }
            try manager.copyItem(at: fileURL, to: temporaryURL)
            if manager.fileExists(atPath: backupURL.path) {
                _ = try manager.replaceItemAt(backupURL, withItemAt: temporaryURL)
            } else {
                try manager.moveItem(at: temporaryURL, to: backupURL)
            }
        } catch {
            try? manager.removeItem(at: temporaryURL)
            throw .unwritable(error.localizedDescription)
        }
    }

    /// Renames the file to `<name>.unreadable-<date>`, keeping it byte for byte.
    public func setAsideUnreadableFile() throws(StoreError) -> String? {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else { return nil }
        let stamp = ISO8601DateFormatter.string(
            from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withTime]
        )
        let target = sibling(Self.unreadableSuffix + stamp)
        do {
            try manager.moveItem(at: fileURL, to: target)
        } catch {
            throw .unwritable(error.localizedDescription)
        }
        return target.lastPathComponent
    }

    private func sibling(_ suffix: String) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent(fileURL.lastPathComponent + suffix)
    }
}
