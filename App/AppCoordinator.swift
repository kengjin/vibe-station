import Foundation
import Observation
import os
import VibeCore

@MainActor
@Observable
final class AppCoordinator {
    static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AppCoordinator")

    private(set) var tracker: DisplayTracker
    private(set) var lastError: String?
    private(set) var isAccessibilityGranted: Bool
    private(set) var isSaving = false
    private(set) var lastSaveSummary: String?
    /// True while a restore or desktop catch-up is moving windows. Only one runs at a
    /// time: see `beginRestoring()`.
    private(set) var isRestoring = false
    /// Set only by the coordinator and its extensions.
    var lastRestoreSummary: String?
    /// Whether window changes are saved automatically. Remembered across launches.
    private(set) var isAutoSaveEnabled: Bool
    /// Apps the user excluded in Settings, by bundle ID, sorted.
    private(set) var excludedApps: [String]
    /// Experimental: remember which desktop each window is on. Off by default.
    private(set) var isSpacesEnabled: Bool

    @ObservationIgnored let displayProvider: any DisplayProviding
    @ObservationIgnored private let repository: any LocationRepository
    @ObservationIgnored let windowProvider: any WindowProviding
    @ObservationIgnored let windowRestorer: any WindowRestoring
    @ObservationIgnored let appLauncher: any AppLaunching
    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored let secondPassDelay: Duration
    @ObservationIgnored private let accessibility: any AccessibilityPermission
    /// The filter before the user's exclusions are added.
    @ObservationIgnored private let baseFilter: LayoutFilter
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let autoSaveDelay: Duration
    /// Asks the OS whether the screen is locked right now, to recover from a missed unlock.
    @ObservationIgnored private let isScreenLocked: @MainActor () -> Bool
    @ObservationIgnored private let startObserving: Bool
    @ObservationIgnored private var observer: DisplayChangeObserver?
    @ObservationIgnored private var accessibilityObserver: AccessibilityChangeObserver?
    @ObservationIgnored private var windowObserver: WindowChangeObserver?
    @ObservationIgnored private var spaceObserver: SpaceChangeObserver?
    @ObservationIgnored private var lockObserver: SessionLockObserver?
    @ObservationIgnored let spacesProvider: any SpacesProviding
    @ObservationIgnored let catchUpDelay: Duration
    /// Windows from the last restore that wait on desktops that weren't showing.
    @ObservationIgnored var pendingSpaceRestore: PendingSpaceRestore?
    /// The catch-up started by switching desktop. Exposed for tests.
    @ObservationIgnored var pendingCatchUp: Task<Void, Never>?
    /// Restores waiting for the running one to finish.
    /// True when the store couldn't be read or moved aside: saving is refused so
    /// the unreadable file is never overwritten.
    @ObservationIgnored private var isStoreProtected = false
    @ObservationIgnored private var restoreWaiters: [CheckedContinuation<Void, Never>] = []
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
        spacesProvider: any SpacesProviding = CGSSpacesProvider(),
        catchUpDelay: Duration = .milliseconds(300),
        preferences: Preferences = Preferences(),
        secondPassDelay: Duration = .milliseconds(500),
        accessibility: any AccessibilityPermission = SystemAccessibilityPermission(),
        layoutFilter: LayoutFilter = LayoutFilter(),
        now: @escaping @Sendable () -> Date = Date.init,
        autoSaveDelay: Duration = AutoSavePolicy.debounce,
        settleDelay: Duration = DisplayTracker.defaultSettleDelay,
        isScreenLocked: @escaping @MainActor () -> Bool = SessionLockObserver.isScreenLocked,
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
        self.isScreenLocked = isScreenLocked
        self.secondPassDelay = secondPassDelay
        self.accessibility = accessibility
        baseFilter = layoutFilter
        excludedApps = preferences.excludedApps
        isSpacesEnabled = preferences.isSpacesEnabled
        self.spacesProvider = spacesProvider
        self.catchUpDelay = catchUpDelay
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
            protectUnreadableStore()
        }
        tracker = .initial(locations: locations, settleDelay: tracker.settleDelay)
        if startObserving {
            let observer = DisplayChangeObserver { [weak self] event in self?.send(event) }
            observer.start()
            self.observer = observer
            let lockObserver = SessionLockObserver { [weak self] event in self?.send(event) }
            lockObserver.start()
            self.lockObserver = lockObserver
            let accessibilityObserver = AccessibilityChangeObserver { [weak self] in self?.refreshAccessibility() }
            accessibilityObserver.start()
            self.accessibilityObserver = accessibilityObserver
            let spaceObserver = SpaceChangeObserver { [weak self] in self?.activeSpaceChanged() }
            spaceObserver.start()
            self.spaceObserver = spaceObserver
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

    /// Window shortcuts run only on stable displays and never during a restore.
    /// The lock state is ignored: if it is ever stale, shortcuts must keep working.
    var canRunWindowActions: Bool {
        isAccessibilityGranted && tracker.isDisplayStable && !isRestoring
    }

    /// Clears a lock the OS no longer reports, for when the unlock notification was missed.
    /// Otherwise auto-save, and a restore held for unlock, would stay frozen until the next lock.
    func reconcileSessionLock() {
        guard tracker.isSessionLocked, !isScreenLocked() else { return }
        Self.log.notice("Screen is unlocked but no unlock event arrived; resuming")
        send(.sessionUnlocked)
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
        let layout = buildLayout(from: snapshots, previous: location.preferredLayout)
        let updated = tracker.locations.map { $0.id == location.id ? $0.withPinnedLayout(layout) : $0 }
        try persist(updated)
        send(.locationsUpdated(updated))
        lastSaveSummary = Self.summary(for: layout)
        MemoryRelief.releaseFreePages()
    }

    var canRestoreLayout: Bool {
        isAccessibilityGranted && currentPreferredLayout != nil && !isRestoring && !isSaving
    }

    /// Puts the current location's saved layout back: launches missing apps (unless
    /// `launchApps` is false), then moves windows. Never changes saved data.
    ///
    /// Only one restore runs at a time. With `waitIfBusy` (auto-restore) it waits for a
    /// running one to finish; otherwise it throws `restoreInProgress`.
    func restoreLayout(launchApps: Bool = true, waitIfBusy: Bool = false) async throws(CoordinatorError) {
        if waitIfBusy {
            await waitUntilIdle()
        }
        guard !isRestoring else { throw .restoreInProgress }
        guard let location = tracker.currentLocation, let layout = location.preferredLayout else {
            throw .noSavedLayout
        }
        guard isAccessibilityGranted else { throw .accessibilityNeeded }
        beginRestoring()
        defer { endRestoring() }
        let generation = tracker.generation
        let report = try await runRestore(layout: layout, generation: generation, launchApps: launchApps)
        guard tracker.currentLocation?.id == location.id else { throw .locationChanged }
        rememberWindowsOnOtherSpaces(report.plan.onOtherSpaces, location: location.id, generation: generation)
        if !report.plan.invalid.isEmpty {
            Self.log.error("Skipped \(report.plan.invalid.count) damaged window record(s) in the saved layout")
        }
        let summary = report.summary.text
        lastRestoreSummary = summary
        MemoryRelief.releaseFreePages()
        Self.log.notice("Restore finished: \(summary, privacy: .public)")
    }

    /// Called when a read finds Accessibility access was withdrawn.
    func markAccessibilityLost() {
        isAccessibilityGranted = false
    }

    /// Marks a restore as running. Callers must already have checked `isRestoring`
    /// on the main actor with no suspension in between, so two can never overlap.
    func beginRestoring() {
        assert(!isRestoring, "A restore is already running")
        isRestoring = true
        // A save now would capture windows halfway to their targets.
        cancelAutoSave()
    }

    func endRestoring() {
        isRestoring = false
        let waiters = restoreWaiters
        restoreWaiters = []
        waiters.forEach { $0.resume() }
    }

    /// Returns once no restore is running.
    func waitUntilIdle() async {
        while isRestoring {
            await withCheckedContinuation { restoreWaiters.append($0) }
        }
    }

    /// Turns auto-save on or off and remembers the choice. Turning it off
    /// cancels a save that's waiting. Restore and Save Layout Now are unaffected.
    /// Turns Spaces support on or off and remembers the choice. Turning it off
    /// forgets windows waiting on other desktops.
    func setSpacesEnabled(_ enabled: Bool) {
        guard enabled != isSpacesEnabled else { return }
        preferences.setSpacesEnabled(enabled)
        isSpacesEnabled = enabled
        if !enabled {
            pendingSpaceRestore = nil
            pendingCatchUp?.cancel()
        }
        Self.log.notice("Spaces support \(enabled ? "enabled" : "disabled", privacy: .public)")
    }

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

    /// Moves an unreadable store aside before anything can overwrite it. If even that
    /// fails, saving is refused for the rest of the session.
    private func protectUnreadableStore() {
        do {
            if let name = try repository.setAsideUnreadableFile() {
                lastError = "Saved locations couldn't be loaded. The file was kept as \(name). Starting with none."
                Self.log.notice("Unreadable store kept as \(name, privacy: .public)")
            } else {
                lastError = "Saved locations couldn't be loaded. Starting with none."
            }
        } catch {
            isStoreProtected = true
            lastError = CoordinatorError.storeUnreadable.localizedDescription
            Self.log.error("Couldn't set aside the store: \(String(describing: error), privacy: .public)")
        }
    }

    func persist(_ locations: [Location]) throws(CoordinatorError) {
        guard !isStoreProtected else { throw .storeUnreadable }
        do {
            try repository.save(locations)
        } catch {
            Self.log.error("Saving layout failed: \(String(describing: error), privacy: .public)")
            throw .saveFailed(error)
        }
    }

    func send(_ event: DisplayEvent) {
        if [.reconfigurationBegan, .reconfigurationEnded, .sessionLocked].contains(event) {
            // Freeze at once: macOS is about to pile windows onto the remaining screen,
            // or hide them behind the lock screen.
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
        case let .restoreRequested(_, launchApps):
            scheduleAutoRestore(launchApps: launchApps)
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
