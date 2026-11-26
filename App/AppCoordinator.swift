import Foundation
import Observation
import os
import VibeCore

enum CoordinatorError: Error, Equatable, LocalizedError {
    case notReadyToName
    case invalidName(LocationError)
    case saveFailed(StoreError)

    var errorDescription: String? {
        switch self {
        case .notReadyToName:
            "There is no new location to name right now."
        case .invalidName(.emptyName):
            "Please enter a name."
        case let .invalidName(.nameTooLong(limit)):
            "The name must be \(limit) characters or fewer."
        case .saveFailed:
            "Couldn't save the location. Check disk space and permissions, then try again."
        }
    }
}

@MainActor
@Observable
final class AppCoordinator {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AppCoordinator")

    private(set) var tracker: DisplayTracker
    private(set) var lastError: String?

    @ObservationIgnored private let displayProvider: any DisplayProviding
    @ObservationIgnored private let repository: any LocationRepository
    @ObservationIgnored private let startObserving: Bool
    @ObservationIgnored private var observer: DisplayChangeObserver?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    init(
        displayProvider: any DisplayProviding = CGDisplayProvider(),
        repository: any LocationRepository,
        settleDelay: Duration = DisplayTracker.defaultSettleDelay,
        startObserving: Bool = true
    ) {
        self.displayProvider = displayProvider
        self.repository = repository
        self.startObserving = startObserving
        tracker = .initial(locations: [], settleDelay: settleDelay)
    }

    static func live() -> AppCoordinator {
        do {
            let url = try JSONLocationRepository.defaultFileURL()
            return AppCoordinator(repository: JSONLocationRepository(fileURL: url))
        } catch {
            log.error("Location store unavailable: \(String(describing: error), privacy: .public)")
            let coordinator = AppCoordinator(repository: InMemoryLocationRepository())
            coordinator.lastError = "Locations can't be saved: the data folder is unavailable."
            return coordinator
        }
    }

    var menuStatus: MenuBarStatus {
        tracker.menuStatus
    }

    var currentDisplays: [DisplayInfo] {
        tracker.currentDisplays
    }

    var currentLocationName: String? {
        tracker.currentLocation?.name
    }

    /// Loads saved locations, starts listening for display changes and takes
    /// the first reading. Calling it again does nothing.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        var locations: [Location] = []
        do {
            locations = try repository.load()
        } catch {
            Self.log.error("Loading locations failed: \(String(describing: error), privacy: .public)")
            lastError = "Saved locations couldn't be loaded. Starting with none."
        }
        tracker = .initial(locations: locations, settleDelay: tracker.settleDelay)
        if startObserving {
            let observer = DisplayChangeObserver { [weak self] event in self?.send(event) }
            observer.start()
            self.observer = observer
        }
        send(.settled(displayProvider.currentDisplays()))
    }

    func send(_ event: DisplayEvent) {
        let (next, effects) = tracker.handle(event)
        tracker = next
        effects.forEach(perform)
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
        let updated = tracker.locations + [location]
        do {
            try repository.save(updated)
        } catch {
            Self.log.error("Saving locations failed: \(String(describing: error), privacy: .public)")
            throw .saveFailed(error)
        }
        send(.locationsUpdated(updated))
    }

    private func perform(_ effect: DisplayEffect) {
        switch effect {
        case let .scheduleSettle(delay):
            scheduleSettle(after: delay)
        case let .locationEntered(location):
            Self.log.info("Entered location \(location.name, privacy: .private)")
        case let .unknownLocationDetected(fingerprint):
            Self.log.info("Unknown location with \(fingerprint.displayCount) display(s)")
        }
    }

    private func scheduleSettle(after delay: Duration) {
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            // Task.sleep only throws CancellationError, which means a newer timer replaced this one.
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            send(.settled(displayProvider.currentDisplays()))
        }
    }
}
