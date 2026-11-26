import Foundation
import Synchronization
import VibeCore

/// Keeps locations in memory only. Used as a fallback when the JSON store
/// can't be opened, and by tests (which can make saves fail).
final class InMemoryLocationRepository: LocationRepository {
    private struct State {
        var locations: [Location]
        var loadError: StoreError?
        var saveError: StoreError?
        var saveCount = 0
    }

    private let state: Mutex<State>

    init(locations: [Location] = [], loadError: StoreError? = nil, saveError: StoreError? = nil) {
        state = Mutex(State(locations: locations, loadError: loadError, saveError: saveError))
    }

    var saved: [Location] {
        state.withLock { $0.locations }
    }

    /// Number of successful saves.
    var saveCount: Int {
        state.withLock { $0.saveCount }
    }

    func setSaveError(_ error: StoreError?) {
        state.withLock { $0.saveError = error }
    }

    func load() throws(StoreError) -> [Location] {
        let (locations, error) = state.withLock { ($0.locations, $0.loadError) }
        if let error {
            throw error
        }
        return locations
    }

    func save(_ locations: [Location]) throws(StoreError) {
        let error = state.withLock { state -> StoreError? in
            if let error = state.saveError {
                return error
            }
            state.locations = locations
            state.saveCount += 1
            return nil
        }
        if let error {
            throw error
        }
    }
}
