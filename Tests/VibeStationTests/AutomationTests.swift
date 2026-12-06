import Foundation
import Testing
import VibeCore
@testable import VibeStation

/// Shared setup: an "Office" location on laptop + office displays.
@MainActor
private struct AutoRig {
    static let displays = [TestDisplays.laptop, TestDisplays.office]
    static let savedFrame = Rect(x: 100, y: 100, width: 800, height: 600)
    static let otherFrame = Rect(x: 300, y: 300, width: 500, height: 400)

    let coordinator: AppCoordinator
    let repository: InMemoryLocationRepository
    let provider: FakeWindowProvider
    let displayProvider: FakeDisplayProvider
    let restorer: FakeWindowRestorer
    let launcher: FakeAppLauncher
    let screenLock: FakeScreenLock
    let accessibility: FakeAccessibility

    init(
        layout: [WindowSnapshot] = [],
        provider: FakeWindowProvider = FakeWindowProvider(),
        displayProvider: FakeDisplayProvider = FakeDisplayProvider(AutoRig.displays),
        restorer: FakeWindowRestorer = FakeWindowRestorer(),
        launcher: FakeAppLauncher = FakeAppLauncher(),
        preferences: Preferences = Preferences(storage: InMemoryPreferenceStorage()),
        granted: Bool = true,
        screenLock: FakeScreenLock = FakeScreenLock()
    ) throws {
        var location = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: Self.displays))
        if !layout.isEmpty {
            let saved = LayoutBuilder.build(
                from: layout, displays: Self.displays, filter: LayoutFilter(), capturedAt: Date()
            )
            location = location.withLayout(saved)
        }
        repository = InMemoryLocationRepository(locations: [location])
        self.provider = provider
        self.displayProvider = displayProvider
        self.restorer = restorer
        self.launcher = launcher
        self.screenLock = screenLock
        let accessibility = FakeAccessibility(isGranted: granted)
        self.accessibility = accessibility
        coordinator = AppCoordinator(
            displayProvider: displayProvider,
            repository: repository,
            windowProvider: provider,
            windowRestorer: restorer,
            appLauncher: launcher,
            preferences: preferences,
            secondPassDelay: .milliseconds(1),
            accessibility: accessibility,
            autoSaveDelay: .milliseconds(1),
            autoRestoreRetryDelay: .milliseconds(1),
            settleDelay: .seconds(60),
            isScreenLocked: { screenLock.isLocked },
            startObserving: false
        )
        coordinator.start()
    }

    var savedLocation: Location? {
        repository.saved.first
    }

    /// Unplug and replug: the displays settle on the laptop screen alone, then back on Office.
    func reconnect() async {
        coordinator.send(.reconfigurationBegan)
        coordinator.send(.settled([TestDisplays.laptop]))
        coordinator.send(.reconfigurationBegan)
        coordinator.send(.settled(Self.displays))
        await coordinator.pendingAutoRestore?.value
    }

    /// Sleep and wake (or a display blip): the displays come back to Office without settling elsewhere.
    func wake() async {
        coordinator.send(.reconfigurationBegan)
        coordinator.send(.settled(Self.displays))
        await coordinator.pendingAutoRestore?.value
    }
}

@MainActor
@Suite("Auto-save")
struct AutoSaveTests {
    @Test("a window change on a known location saves the auto layout after the debounce")
    func savesAfterDebounce() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.windowsChanged()
        await rig.coordinator.pendingAutoSave?.value
        let layout = try #require(rig.savedLocation?.layout)
        #expect(layout.windows.map(\.title) == ["Main"])
        #expect(rig.savedLocation?.pinnedLayout == nil)
    }

    @Test("a burst of changes is saved once")
    func debounced() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        for _ in 0 ..< 5 {
            rig.coordinator.windowsChanged()
        }
        await rig.coordinator.pendingAutoSave?.value
        #expect(rig.provider.callCount == 1)
        #expect(rig.repository.saveCount == 1)
    }

    @Test("displays starting to change cancel a pending auto-save")
    func cancelledByReconfiguration() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.windowsChanged()
        let pending = rig.coordinator.pendingAutoSave
        rig.coordinator.send(.reconfigurationBegan)
        await pending?.value
        #expect(rig.provider.callCount == 0)
        #expect(rig.savedLocation?.layout == nil)
    }

    @Test("a read that finishes after a monitor was unplugged is thrown away")
    func discardedWhenDisplaysChangeMidRead() async throws {
        let displayProvider = FakeDisplayProvider(AutoRig.displays)
        let provider = FakeWindowProvider([TestWindows.window("Pile-up")]) {
            displayProvider.set([TestDisplays.laptop])
        }
        let rig = try AutoRig(provider: provider, displayProvider: displayProvider)
        rig.coordinator.windowsChanged()
        await rig.coordinator.pendingAutoSave?.value
        #expect(provider.callCount == 1)
        #expect(rig.savedLocation?.layout == nil)
    }

    @Test("window changes are ignored while displays are changing or the location is unknown")
    func ignoredWhenNotStable() throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.send(.reconfigurationBegan)
        rig.coordinator.windowsChanged()
        #expect(rig.coordinator.pendingAutoSave == nil)
        rig.coordinator.send(.settled([TestDisplays.office]))
        rig.coordinator.windowsChanged()
        #expect(rig.coordinator.pendingAutoSave == nil)
    }

    @Test("without Accessibility access nothing is read")
    func notGranted() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]), granted: false)
        rig.coordinator.windowsChanged()
        await rig.coordinator.pendingAutoSave?.value
        #expect(rig.provider.callCount == 0)
    }

    @Test("an unchanged layout isn't written again")
    func unchangedNotRewritten() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.windowsChanged()
        await rig.coordinator.pendingAutoSave?.value
        rig.coordinator.windowsChanged()
        await rig.coordinator.pendingAutoSave?.value
        #expect(rig.provider.callCount == 2)
        #expect(rig.repository.saveCount == 1)
    }

    @Test("an empty read never replaces the saved layout")
    func emptyReadIgnored() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let rig = try AutoRig(layout: [main], provider: FakeWindowProvider([]))
        let before = rig.savedLocation?.layout
        rig.coordinator.windowsChanged()
        await rig.coordinator.pendingAutoSave?.value
        #expect(rig.savedLocation?.layout == before)
        #expect(rig.repository.saveCount == 0)
    }
}

@MainActor
@Suite("Auto-save setting")
struct AutoSaveSettingTests {
    @Test("auto-save is on by default")
    func onByDefault() throws {
        let rig = try AutoRig()
        #expect(rig.coordinator.isAutoSaveEnabled)
    }

    @Test("with auto-save off, window changes don't read or save anything")
    func offMeansNoSave() throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.setAutoSaveEnabled(false)
        rig.coordinator.windowsChanged()
        #expect(rig.coordinator.pendingAutoSave == nil)
        #expect(rig.provider.callCount == 0)
    }

    @Test("turning auto-save off cancels a save that's already waiting")
    func offCancelsPending() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.windowsChanged()
        let pending = rig.coordinator.pendingAutoSave
        rig.coordinator.setAutoSaveEnabled(false)
        await pending?.value
        #expect(rig.provider.callCount == 0)
    }

    @Test("the setting is remembered across launches")
    func persisted() throws {
        let storage = InMemoryPreferenceStorage()
        let first = try AutoRig(preferences: Preferences(storage: storage))
        first.coordinator.setAutoSaveEnabled(false)
        let second = try AutoRig(preferences: Preferences(storage: storage))
        #expect(!second.coordinator.isAutoSaveEnabled)
    }

    @Test("auto-restore still runs with auto-save off")
    func restoreUnaffected() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(windows: [away], runningBundleIDs: ["com.example.app"])
        let rig = try AutoRig(layout: [main], restorer: restorer)
        rig.coordinator.setAutoSaveEnabled(false)
        await rig.reconnect()
        #expect(restorer.session.appliedBatches.count == 1)
    }
}

@MainActor
@Suite("Auto-restore")
struct AutoRestoreTests {
    private let running: Set<String> = ["com.example.app"]

    @Test("launching the app doesn't move any windows")
    func notAtLaunch() throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let rig = try AutoRig(layout: [main], restorer: FakeWindowRestorer(windows: [main], runningBundleIDs: running))
        #expect(rig.coordinator.pendingAutoRestore == nil)
        #expect(rig.restorer.openCount == 0)
    }

    @Test("reconnecting the monitors restores the layout with no clicks")
    func restoresOnReconnect() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(windows: [away], runningBundleIDs: running)
        let rig = try AutoRig(layout: [main], restorer: restorer)
        await rig.reconnect()
        #expect(restorer.session.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
        #expect(rig.coordinator.lastRestoreSummary?.hasPrefix("Restored 1 window") == true)
    }

    @Test("missing apps are launched, then their windows are restored")
    func launchesMissingApps() async throws {
        let mail = TestWindows.window("Inbox", bundleID: "com.example.mail", frame: AutoRig.savedFrame)
        let before = FakeRestoreSession(windows: [], runningBundleIDs: [], script: [])
        let after = FakeRestoreSession(
            windows: [TestWindows.window("Inbox", bundleID: "com.example.mail", frame: AutoRig.otherFrame)],
            runningBundleIDs: ["com.example.mail"],
            script: []
        )
        let restorer = FakeWindowRestorer(sessions: [before, after])
        let rig = try AutoRig(layout: [mail], restorer: restorer)
        await rig.reconnect()
        #expect(rig.launcher.launched.map { $0.map(\.bundleID) } == [["com.example.mail"]])
        #expect(after.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
        #expect(rig.coordinator.lastRestoreSummary == "Restored 1 window · 1 app launched")
    }

    @Test("waking at the same location restores windows but doesn't launch quit apps")
    func wakeDoesNotLaunch() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let mail = TestWindows.window("Inbox", bundleID: "com.example.mail", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(windows: [away], runningBundleIDs: running)
        let rig = try AutoRig(layout: [main, mail], restorer: restorer)
        await rig.wake()
        #expect(rig.launcher.launched.isEmpty)
        #expect(restorer.session.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
    }

    @Test("waking to the lock screen waits for unlock before restoring")
    func wakeToLockScreenWaitsForUnlock() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(windows: [away], runningBundleIDs: running)
        let rig = try AutoRig(layout: [main], restorer: restorer)
        rig.coordinator.send(.sessionLocked)
        await rig.wake()
        #expect(restorer.openCount == 0)
        rig.coordinator.send(.sessionUnlocked)
        rig.coordinator.send(.settled(AutoRig.displays))
        await rig.coordinator.pendingAutoRestore?.value
        #expect(restorer.session.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
    }

    @Test("locking the screen cancels a pending auto-save")
    func lockCancelsAutoSave() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.windowsChanged()
        let pending = rig.coordinator.pendingAutoSave
        rig.screenLock.isLocked = true
        rig.coordinator.send(.sessionLocked)
        await pending?.value
        #expect(rig.provider.callCount == 0)
        rig.coordinator.windowsChanged()
        #expect(rig.coordinator.pendingAutoSave == nil)
    }

    @Test("a missed unlock notification doesn't freeze auto-save for good")
    func missedUnlockRecovers() async throws {
        let rig = try AutoRig(provider: FakeWindowProvider([TestWindows.window("Main")]))
        rig.coordinator.send(.sessionLocked)
        // The screen is unlocked, but the unlock notification never arrived.
        rig.coordinator.windowsChanged()
        #expect(rig.coordinator.tracker.isSessionLocked == false)
        await rig.coordinator.pendingAutoSave?.value
        #expect(rig.savedLocation?.layout?.windows.count == 1)
    }

    @Test("window shortcuts still run if the app wrongly thinks the screen is locked")
    func windowActionsIgnoreLockState() throws {
        let rig = try AutoRig()
        rig.coordinator.send(.sessionLocked)
        #expect(rig.coordinator.canRunWindowActions)
        rig.coordinator.send(.reconfigurationBegan)
        #expect(rig.coordinator.canRunWindowActions == false)
    }

    @Test("a read refused during sleep doesn't stop the restore after wake")
    func refusedReadDuringSleepKeepsAccess() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(windows: [away], runningBundleIDs: running)
        let rig = try AutoRig(layout: [main], restorer: restorer)
        // Asleep, every app refused Accessibility calls, though the permission is intact.
        rig.coordinator.markAccessibilityLost()
        #expect(rig.coordinator.isAccessibilityGranted)
        await rig.wake()
        #expect(restorer.session.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
    }

    @Test("a stale 'no access' is corrected before the restore after wake")
    func staleAccessIsRefreshedOnWake() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(windows: [away], runningBundleIDs: running)
        let rig = try AutoRig(layout: [main], restorer: restorer, granted: false)
        rig.accessibility.isGranted = true
        await rig.wake()
        #expect(rig.coordinator.isAccessibilityGranted)
        #expect(restorer.session.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
    }

    @Test("unlocking the screen re-reads the permission")
    func unlockRefreshesAccess() throws {
        let rig = try AutoRig(granted: false)
        rig.accessibility.isGranted = true
        rig.coordinator.send(.sessionUnlocked)
        #expect(rig.coordinator.isAccessibilityGranted)
    }

    @Test("an auto-restore whose first read fails tries again")
    func autoRestoreRetries() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let away = TestWindows.window("Main", frame: AutoRig.otherFrame)
        let restorer = FakeWindowRestorer(
            windows: [away], runningBundleIDs: running, transientFailure: (1, .readFailed("asleep"))
        )
        let rig = try AutoRig(layout: [main], restorer: restorer)
        await rig.wake()
        #expect(restorer.openCount == 2)
        #expect(restorer.session.appliedBatches.first?.map(\.target) == [AutoRig.savedFrame])
    }

    @Test("an auto-restore gives up after its retries")
    func autoRestoreGivesUp() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let restorer = FakeWindowRestorer(transientFailure: (5, .readFailed("asleep")))
        let rig = try AutoRig(layout: [main], restorer: restorer)
        await rig.wake()
        #expect(restorer.openCount == AppCoordinator.autoRestoreRetries + 1)
        #expect(!rig.coordinator.isRestoring)
    }

    @Test("a manual restore launches missing apps too")
    func manualLaunches() async throws {
        let mail = TestWindows.window("Inbox", bundleID: "com.example.mail", frame: AutoRig.savedFrame)
        let rig = try AutoRig(layout: [mail], launcher: FakeAppLauncher(failing: ["com.example.mail"]))
        try await rig.coordinator.restoreLayout()
        #expect(rig.launcher.launched.count == 1)
        #expect(rig.coordinator.lastRestoreSummary == "Restored 0 windows · 1 app couldn't be launched")
    }

    @Test("displays changing while apps launch abandon the restore")
    func abandonedMidLaunch() async throws {
        let mail = TestWindows.window("Inbox", bundleID: "com.example.mail", frame: AutoRig.savedFrame)
        let restorer = FakeWindowRestorer()
        let coordinatorBox = WeakBox()
        let launcher = FakeAppLauncher { coordinatorBox.coordinator?.send(.reconfigurationBegan) }
        let rig = try AutoRig(layout: [mail], restorer: restorer, launcher: launcher)
        coordinatorBox.coordinator = rig.coordinator
        await rig.reconnect()
        #expect(restorer.sessions.allSatisfy { $0.appliedBatches.isEmpty })
        #expect(restorer.openCount == 1)
        #expect(!rig.coordinator.isRestoring)
    }

    @Test("window changes during a restore don't trigger an auto-save")
    func noAutoSaveWhileRestoring() async throws {
        let main = TestWindows.window("Main", frame: AutoRig.savedFrame)
        let coordinatorBox = WeakBox()
        let launcher = FakeAppLauncher { coordinatorBox.coordinator?.windowsChanged() }
        let mail = TestWindows.window("Inbox", bundleID: "com.example.mail", frame: AutoRig.savedFrame)
        let rig = try AutoRig(
            layout: [main, mail],
            restorer: FakeWindowRestorer(windows: [main], runningBundleIDs: running),
            launcher: launcher
        )
        coordinatorBox.coordinator = rig.coordinator
        await rig.reconnect()
        #expect(rig.coordinator.pendingAutoSave == nil)
    }
}

@MainActor
private final class WeakBox {
    weak var coordinator: AppCoordinator?
}
