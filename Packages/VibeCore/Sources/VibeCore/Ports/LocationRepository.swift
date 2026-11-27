import Foundation

/// Persists the saved locations. Adapters decide where and how they are kept.
public protocol LocationRepository: Sendable {
    func load() throws(StoreError) -> [Location]
    func save(_ locations: [Location]) throws(StoreError)
    /// Moves a file that failed to load out of the way, so the next save can't
    /// overwrite it. Returns the new file name, or nil if there was nothing to move.
    func setAsideUnreadableFile() throws(StoreError) -> String?
}

public extension LocationRepository {
    /// Stores with nothing on disk have nothing to set aside.
    func setAsideUnreadableFile() throws(StoreError) -> String? {
        nil
    }
}

/// Failures when reading or writing the location store.
public enum StoreError: Error, Equatable, Sendable {
    /// I/O failure while reading. The message comes from the underlying error.
    case unreadable(String)
    /// The JSON is invalid or fails validation.
    case corrupt(String)
    /// The schema version is newer than this app understands.
    case unsupportedVersion(Int)
    /// I/O failure while writing. The message comes from the underlying error.
    case unwritable(String)
}
