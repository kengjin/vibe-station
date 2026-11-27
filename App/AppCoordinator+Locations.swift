import Foundation
import VibeCore

/// Naming, renaming and deleting locations.
extension AppCoordinator {
    /// All saved locations, alphabetically, for the Locations menu.
    var sortedLocations: [Location] {
        LocationCatalog.sortedForDisplay(tracker.locations)
    }

    var currentLocationID: UUID? {
        tracker.currentLocation?.id
    }

    /// Saves the current, unrecognised display set as a named location.
    func nameCurrentLocation(_ name: String) throws(CoordinatorError) {
        guard menuStatus.needsName else { throw .notReadyToName }
        let location: Location
        do {
            location = try Location.make(
                name: name,
                fingerprint: LocationFingerprint(displays: tracker.currentDisplays)
            )
        } catch {
            throw .invalidName(error)
        }
        try commit { locations throws(CatalogError) in try LocationCatalog.adding(location, to: locations) }
    }

    func renameLocation(_ id: UUID, to name: String) throws(CoordinatorError) {
        try commit { locations throws(CatalogError) in try LocationCatalog.renaming(id, to: name, in: locations) }
    }

    /// Forgets a location and its layouts. If it's the current one, the
    /// displays become a new, unnamed location again.
    func deleteLocation(_ id: UUID) throws(CoordinatorError) {
        try commit { locations throws(CatalogError) in try LocationCatalog.removing(id, from: locations) }
    }

    /// Largest file accepted for import. Real exports are a few hundred KB at most.
    static let maxImportBytes = 5 * 1024 * 1024

    /// All locations and their layouts, in the same JSON format as the store.
    func exportLocations() throws(CoordinatorError) -> Data {
        do {
            return try LocationCodec.encode(tracker.locations)
        } catch {
            Self.log.error("Export failed: \(String(describing: error), privacy: .public)")
            throw .exportFailed
        }
    }

    /// Merges an export into the saved locations (see `LocationImport` for the rules) and saves.
    @discardableResult
    func importLocations(from data: Data) throws(CoordinatorError) -> ImportResult {
        guard data.count <= Self.maxImportBytes else { throw .importTooLarge }
        let imported: [Location]
        do {
            imported = try LocationCodec.decode(data)
        } catch {
            Self.log.error("Import refused: \(String(describing: error), privacy: .public)")
            throw .importFailed
        }
        let result = LocationImport.merge(imported, into: tracker.locations)
        try persist(result.locations)
        send(.locationsUpdated(result.locations))
        Self.log.notice("Imported \(result.added) new, \(result.replaced) replaced, \(result.skipped) skipped")
        return result
    }

    /// Applies a catalog edit, saves it, and only then updates the in-memory state,
    /// so a failed save leaves everything as it was.
    private func commit(
        _ edit: ([Location]) throws(CatalogError) -> [Location]
    ) throws(CoordinatorError) {
        let updated: [Location]
        do {
            updated = try edit(tracker.locations)
        } catch {
            throw Self.coordinatorError(for: error)
        }
        try persist(updated)
        send(.locationsUpdated(updated))
    }

    private static func coordinatorError(for error: CatalogError) -> CoordinatorError {
        switch error {
        case .notFound: .locationNotFound
        case let .duplicateName(name): .duplicateName(name)
        case let .invalidName(reason): .invalidName(reason)
        }
    }
}
