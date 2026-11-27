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
    case duplicateName(String)
    case locationNotFound
    case importFailed
    case importTooLarge
    case exportFailed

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
        case let .duplicateName(name):
            "There's already a location called “\(name)”. Choose another name."
        case .locationNotFound:
            "That location no longer exists."
        case .importFailed:
            "That file isn't a Vibe Station export, or it's damaged or from a newer version."
        case .importTooLarge:
            "That file is too large to be a Vibe Station export."
        case .exportFailed:
            "Couldn't export the locations."
        }
    }
}

@MainActor
@Observable
final class AppCoordinator {
    static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AppCoordinator")

    private(set) var tracker: DisplayTracker
    private(set) var lastError: String?
    private(set) var isAccessibilityGranted: Bool
    private(set) var isSaving = false
    private(set) var lastSaveSummary: String?
    private(set) var isRestoring = false
    private(set) var lastRestoreSummary: String?
    /// Whether window changes are saved automatically. Remembered across launches.
    private(set) var isAutoSaveEnabled: Bool
    /// Apps the user excluded in Settings, by bundle ID, sorted.
    private(set) var excludedApps: [String]

    @ObservationIgnored let displayProvider: any DisplayProviding
    @ObservationIgnored private let repository: any LocationRepository
    @ObservationIgnored private let windowProvider: any WindowProviding
    @ObservationIgnored private let windowRestorer: any WindowRestoring
    @ObservationIgnored private let appLauncher: any AppLaunching
    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored private let secondPassDelay: Duration
    @ObservationIgnored private let accessibility: any AccessibilityPermission
    /// The filter before the user's exclusions are added.
    @ObservationIgnored private let baseFilter: LayoutFilter
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let autoSaveDelay: Duration
    @ObservationIgnored private let startObserving: Bool
    @ObservationIgnored private var observer: DisplayChangeObserver?
    @ObservationIgnored private var accessibilityObserver: AccessibilityChangeObserver?
    @ObservationIgnored private var windowObserver: WindowChangeObserver?
    /// The debounced auto-save, if one is waiting or running. Exposed for tests.
    @ObservationIgnored var pendingAutoSave: Task<Void, Never>?
    /// The restore started by reconnecting to a location. Exposed for tests.
    @ObservationIgnored var pendingAutoRestore: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    init(
        displayProvider: any DisplayProviding = CGDisplayProvider(),
        repository: any LocationRepository,
        windowProvider: any WindowProviding = AXWindowProvider(),
        windowRestorer: any WindowRestoring = AXWindowRestorer(),
        appLauncher: any AppLaunching = WorkspaceAppLauncher(),
        preferences: Preferences = Preferences(),
        secondPassDelay: Duration = .milliseconds(500),
        accessibility: any AccessibilityPermission = SystemAccessibilityPermission(),
        layoutFilter: LayoutFilter = LayoutFilter(),
        now: @escaping @Sendable () -> Date = Date.init,
        autoSaveDelay: Duration = AutoSavePolicy.debounce,
        settleDelay: Duration = DisplayTracker.defaultSettleDelay,
        startObserving: Bool = true
    ) {
        self.displayProvider = displayProvider
        self.repository = repository
        self.windowProvider = windowProvider
        self.windowRestorer = windowRestorer
        self.appLauncher = appLauncher
        self.preferences = preferences
        isAutoSaveEnabled = preferences.isAutoSaveEnabled
        self.autoSaveDelay = autoSaveDelay
        self.secondPassDelay = secondPassDelay
        self.accessibility = accessibility
        baseFilter = layoutFilter
        excludedApps = preferences.excludedApps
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

    /// What gets saved, moved and launched: the base filter plus the user's
    /// exclusions, and never Vibe Station itself.
    var layoutFilter: LayoutFilter {
        LayoutFilter(
            minimumSize: baseFilter.minimumSize,
            excludedBundleIDs: baseFilter.excludedBundleIDs.union(excludedApps).union([VibeCore.bundleID])
        )
    }

    func setExcludedApps(_ bundleIDs: [String]) {
        preferences.setExcludedApps(bundleIDs)
        excludedApps = preferences.excludedApps
        Self.log.notice("Excluded apps: \(self.excludedApps.count)")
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
            let windowObserver = WindowChangeObserver { [weak self] in self?.windowsChanged() }
            windowObserver.start()
            self.windowObserver = windowObserver
        }
        refreshAccessibility()
        send(.settled(displayProvider.currentDisplays()))
    }

    func refreshAccessibility() {
        let granted = accessibility.isGranted
        if granted != isAccessibilityGranted {
            isAccessibilityGranted = granted
            if granted {
                // AXObservers can only be attached once access is granted.
                windowObserver?.attachToRunningApps()
            }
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

    /// Puts the current location's saved layout back: launches missing apps, then moves
    /// windows. Never changes saved data.
    func restoreLayout() async throws(CoordinatorError) {
        guard let location = tracker.currentLocation, let layout = location.preferredLayout else {
            throw .noSavedLayout
        }
        guard isAccessibilityGranted else { throw .accessibilityNeeded }
        isRestoring = true
        // A save now would capture windows halfway to their targets.
        cancelAutoSave()
        defer { isRestoring = false }
        let report = try await runRestore(layout: layout, generation: tracker.generation)
        guard tracker.currentLocation?.id == location.id else { throw .locationChanged }
        let summary = report.summary.text
        lastRestoreSummary = summary
        Self.log.notice("Restore finished: \(summary, privacy: .public)")
    }

    private func runRestore(layout: Layout, generation: Int) async throws(CoordinatorError) -> RestoreReport {
        let runner = RestoreRunner(
            restorer: windowRestorer,
            launcher: appLauncher,
            displays: tracker.currentDisplays,
            filter: layoutFilter,
            secondPassDelay: secondPassDelay
        )
        let stillCurrent: @Sendable () async -> Bool = { [weak self] in
            await MainActor.run { self?.tracker.generation == generation }
        }
        let result = await Task.detached { await runner.run(layout, stillCurrent: stillCurrent) }.value
        switch result {
        case let .success(report):
            return report
        case .failure(.abandoned):
            Self.log.notice("Restore abandoned: displays changed")
            throw .locationChanged
        case .failure(.read(.accessibilityNotGranted)):
            isAccessibilityGranted = false
            throw .accessibilityNeeded
        case let .failure(.read(.readFailed(message))):
            Self.log.error("Restore failed: \(message, privacy: .public)")
            throw .windowReadFailed
        }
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

    func readWindows() async throws(CoordinatorError) -> [WindowSnapshot] {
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

    /// Turns auto-save on or off and remembers the choice. Turning it off
    /// cancels a save that's waiting. Restore and Save Layout Now are unaffected.
    func setAutoSaveEnabled(_ enabled: Bool) {
        guard enabled != isAutoSaveEnabled else { return }
        preferences.setAutoSaveEnabled(enabled)
        isAutoSaveEnabled = enabled
        if !enabled {
            cancelAutoSave()
        }
        Self.log.notice("Auto-save \(enabled ? "enabled" : "disabled", privacy: .public)")
    }

    func reportAutoSaveFailure() {
        lastError = "Auto-save couldn't write the layout. Check disk space and permissions."
    }

    func persist(_ locations: [Location]) throws(CoordinatorError) {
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
        if event == .reconfigurationBegan || event == .reconfigurationEnded {
            // Freeze at once: macOS is about to pile windows onto the remaining screen.
            cancelAutoSave()
        }
        let (next, effects) = tracker.handle(event)
        tracker = next
        effects.forEach(perform)
    }

    private func perform(_ effect: DisplayEffect) {
        switch effect {
        case let .scheduleSettle(delay):
            scheduleSettle(after: delay)
        case let .locationEntered(location):
            Self.log.info("Entered location \(location.name, privacy: .private)")
        case let .unknownLocationDetected(fingerprint):
            Self.log.info("Unknown location with \(fingerprint.displayCount) display(s)")
        case .restoreRequested:
            scheduleAutoRestore()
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
