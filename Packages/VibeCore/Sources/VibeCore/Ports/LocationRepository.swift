import Foundation

/// Persists the saved locations. Adapters decide where and how they are kept.
public protocol LocationRepository: Sendable {
    func load() throws(StoreError) -> [Location]
    func save(_ locations: [Location]) throws(StoreError)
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
