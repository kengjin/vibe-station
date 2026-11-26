import Foundation
import Observation
import os
import VibeCore

enum CoordinatorError: Error, Equatable, LocalizedError {
    case notReadyToName
    case invalidName(LocationError)
    case saveFailed(StoreError)
    case notReadyToSave
    case noSavedLayout
    case accessibilityNeeded
    case windowReadFailed
    case locationChanged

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
        case .notReadyToSave:
            "Name this location before saving its layout."
        case .noSavedLayout:
            "There's no saved layout for this location yet. Use Save Layout Now first."
        case .accessibilityNeeded:
            "Vibe Station needs Accessibility access to read window positions."
        case .windowReadFailed:
            "Couldn't read your windows. Try again in a moment."
        case .locationChanged:
            "Displays changed while saving. Try again."
        }
    }
}

@MainActor
@Observable
final class AppCoordinator {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AppCoordinator")

    private(set) var tracker: DisplayTracker
    private(set) var lastError: String?
    private(set) var isAccessibilityGranted: Bool
    private(set) var isSaving = false
    private(set) var lastSaveSummary: String?
    private(set) var isRestoring = false
    private(set) var lastRestoreSummary: String?

    @ObservationIgnored private let displayProvider: any DisplayProviding
    @ObservationIgnored private let repository: any LocationRepository
    @ObservationIgnored private let windowProvider: any WindowProviding
    @ObservationIgnored private let windowRestorer: any WindowRestoring
    @ObservationIgnored private let secondPassDelay: Duration
    @ObservationIgnored private let accessibility: any AccessibilityPermission
    @ObservationIgnored private let layoutFilter: LayoutFilter
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let startObserving: Bool
    @ObservationIgnored private var observer: DisplayChangeObserver?
    @ObservationIgnored private var accessibilityObserver: AccessibilityChangeObserver?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    init(
        displayProvider: any DisplayProviding = CGDisplayProvider(),
        repository: any LocationRepository,
        windowProvider: any WindowProviding = AXWindowProvider(),
        windowRestorer: any WindowRestoring = AXWindowRestorer(),
        secondPassDelay: Duration = .milliseconds(500),
        accessibility: any AccessibilityPermission = SystemAccessibilityPermission(),
        layoutFilter: LayoutFilter = LayoutFilter(),
        now: @escaping @Sendable () -> Date = Date.init,
        settleDelay: Duration = DisplayTracker.defaultSettleDelay,
        startObserving: Bool = true
    ) {
        self.displayProvider = displayProvider
        self.repository = repository
        self.windowProvider = windowProvider
        self.windowRestorer = windowRestorer
        self.secondPassDelay = secondPassDelay
        self.accessibility = accessibility
        self.layoutFilter = layoutFilter
        self.now = now
        isAccessibilityGranted = accessibility.isGranted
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

    var currentPreferredLayout: Layout? {
        tracker.currentLocation?.preferredLayout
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
            let accessibilityObserver = AccessibilityChangeObserver { [weak self] in self?.refreshAccessibility() }
            accessibilityObserver.start()
            self.accessibilityObserver = accessibilityObserver
        }
        refreshAccessibility()
        send(.settled(displayProvider.currentDisplays()))
    }

    func refreshAccessibility() {
        let granted = accessibility.isGranted
        if granted != isAccessibilityGranted {
            isAccessibilityGranted = granted
        }
    }

    func requestAccessibility() {
        accessibility.request()
    }

    var canSaveLayout: Bool {
        isAccessibilityGranted && tracker.currentLocation != nil && !isSaving
    }

    /// Reads all windows and stores them as the current location's pinned layout.
    func saveLayoutNow() async throws(CoordinatorError) {
        guard let location = tracker.currentLocation else { throw .notReadyToSave }
        guard isAccessibilityGranted else { throw .accessibilityNeeded }
        isSaving = true
        defer { isSaving = false }
        let snapshots = try await readWindows()
        logSkippedWindows(in: snapshots)
        guard tracker.currentLocation?.id == location.id else { throw .locationChanged }
        let layout = LayoutBuilder.build(
            from: snapshots,
            displays: tracker.currentDisplays,
            filter: layoutFilter,
            capturedAt: now()
        )
        let updated = tracker.locations.map { $0.id == location.id ? $0.withPinnedLayout(layout) : $0 }
        try persist(updated)
        send(.locationsUpdated(updated))
        lastSaveSummary = Self.summary(for: layout)
    }

    var canRestoreLayout: Bool {
        isAccessibilityGranted && currentPreferredLayout != nil && !isRestoring && !isSaving
    }

    /// Moves running apps' windows to the current location's saved layout. Never changes saved data.
    func restoreLayout() async throws(CoordinatorError) {
        guard let location = tracker.currentLocation, let layout = location.preferredLayout else {
            throw .noSavedLayout
        }
        guard isAccessibilityGranted else { throw .accessibilityNeeded }
        isRestoring = true
        defer { isRestoring = false }
        let (plan, outcomes) = try await runRestore(layout: layout)
        guard tracker.currentLocation?.id == location.id else { throw .locationChanged }
        let summary = RestoreSummary(plan: plan, outcomes: outcomes).text
        lastRestoreSummary = summary
        Self.log.notice("Restore finished: \(summary, privacy: .public)")
    }

    private func runRestore(layout: Layout) async throws(CoordinatorError) -> (RestorePlan, [MoveOutcome]) {
        let restorer = windowRestorer
        let displays = tracker.currentDisplays
        let filter = layoutFilter
        let delay = secondPassDelay
        let result = await Task.detached { () -> Result<(RestorePlan, [MoveOutcome]), WindowReadError> in
            do throws(WindowReadError) {
                let session = try restorer.openSession()
                let plan = RestorePlanner.plan(
                    layout: layout,
                    live: session.windows,
                    runningBundleIDs: session.runningBundleIDs,
                    displays: displays,
                    filter: filter
                )
                let outcomes = await Self.applyWithSecondPass(plan.moves, session: session, delay: delay)
                return .success((plan, outcomes))
            } catch {
                return .failure(error)
            }
        }.value
        switch result {
        case let .success(value):
            return value
        case .failure(.accessibilityNotGranted):
            isAccessibilityGranted = false
            throw .accessibilityNeeded
        case let .failure(.readFailed(message)):
            Self.log.error("Restore failed: \(message, privacy: .public)")
            throw .windowReadFailed
        }
    }

    /// Applies the moves, waits, then retries only those that didn't land (apps that animate or snap back).
    private nonisolated static func applyWithSecondPass(
        _ moves: [WindowMove],
        session: any WindowRestoreSession,
        delay: Duration
    ) async -> [MoveOutcome] {
        var outcomes = session.apply(moves)
        let retryIndices = outcomes.indices.filter { outcomes[$0] != .moved }
        guard !retryIndices.isEmpty else { return outcomes }
        // Task.sleep only throws CancellationError; a cancelled restore still finishes its second pass.
        try? await Task.sleep(for: delay)
        let retried = session.apply(retryIndices.map { moves[$0] })
        for (index, outcome) in zip(retryIndices, retried) {
            outcomes[index] = outcome
        }
        return outcomes
    }

    /// Logs every window that won't be saved and why, so a missing window can be explained
    /// with `log show --predicate 'subsystem == "dev.vibestation.VibeStation"'`.
    private func logSkippedWindows(in snapshots: [WindowSnapshot]) {
        let skipped = snapshots.compactMap { snapshot in
            layoutFilter.skipReason(for: snapshot).map { (snapshot, $0) }
        }
        Self.log.notice("Read \(snapshots.count) windows, skipping \(skipped.count)")
        for (window, reason) in skipped {
            let detail = "\(window.appName) \(Int(window.frame.width))x\(Int(window.frame.height)): \(reason)"
            Self.log.notice("Skipped window \(detail, privacy: .public)")
        }
    }

    private func readWindows() async throws(CoordinatorError) -> [WindowSnapshot] {
        let provider = windowProvider
        let result = await Task.detached { () -> Result<[WindowSnapshot], WindowReadError> in
            do throws(WindowReadError) {
                return try .success(provider.snapshot())
            } catch {
                return .failure(error)
            }
        }.value
        switch result {
        case let .success(snapshots):
            return snapshots
        case .failure(.accessibilityNotGranted):
            isAccessibilityGranted = false
            throw .accessibilityNeeded
        case let .failure(.readFailed(message)):
            Self.log.error("Reading windows failed: \(message, privacy: .public)")
            throw .windowReadFailed
        }
    }

    private func persist(_ locations: [Location]) throws(CoordinatorError) {
        do {
            try repository.save(locations)
        } catch {
            Self.log.error("Saving layout failed: \(String(describing: error), privacy: .public)")
            throw .saveFailed(error)
        }
    }

    private static func summary(for layout: Layout) -> String {
        let time = layout.capturedAt.formatted(date: .omitted, time: .shortened)
        return "Saved \(layout.windows.count) windows from \(layout.appCount) apps at \(time)"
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
