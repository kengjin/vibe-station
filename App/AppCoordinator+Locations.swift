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
