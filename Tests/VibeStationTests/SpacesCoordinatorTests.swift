import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("Spaces support")
struct SpacesCoordinatorTests {
    private let displays = [TestDisplays.laptop, TestDisplays.office]
    /// On the office monitor (which starts at x 1512).
    private let savedFrame = Rect(x: 1612, y: 100, width: 800, height: 600)
    private let awayFrame = Rect(x: 1812, y: 300, width: 500, height: 400)

    private struct Rig {
        let coordinator: AppCoordinator
        let repository: InMemoryLocationRepository
        let spaces: FakeSpacesProvider
        let restorer: FakeWindowRestorer
    }

    private func makeRig(
        windows: [WindowSnapshot] = [],
        layout: [WindowRecord] = [],
        spaces: FakeSpacesProvider = FakeSpacesProvider(TestSpaces.snapshot()),
        restorer: FakeWindowRestorer = FakeWindowRestorer(),
        enabled: Bool = true
    ) throws -> Rig {
        var location = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: displays))
        if !layout.isEmpty {
            location = location.withLayout(Layout(windows: layout, capturedAt: Date()))
        }
        let repository = InMemoryLocationRepository(locations: [location])
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: repository,
            windowProvider: FakeWindowProvider(windows),
            windowRestorer: restorer,
            appLauncher: FakeAppLauncher(),
            spacesProvider: spaces,
            catchUpDelay: .milliseconds(1),
            preferences: Preferences(storage: InMemoryPreferenceStorage()),
            secondPassDelay: .milliseconds(1),
            accessibility: FakeAccessibility(),
            settleDelay: .seconds(60),
            startObserving: false
        )
        coordinator.start()
        coordinator.setSpacesEnabled(enabled)
        return Rig(coordinator: coordinator, repository: repository, spaces: spaces, restorer: restorer)
    }

    private func record(onDesktop index: Int?) -> WindowRecord {
        let snapshot = TestWindows.window("Doc", frame: savedFrame)
        return LayoutGeometry.record(for: snapshot, on: TestDisplays.office).withSpaceIndex(index)
    }

    private func offSpace(id: UInt32, frame: Rect) -> OffSpaceWindow {
        OffSpaceWindow(
            windowID: id, bundleID: "com.example.app", appPath: "/Applications/Example.app", appName: "Example",
            frame: frame, spaceID: 102
        )
    }

    @Test("Spaces support is off by default, and then desktops are never read")
    func offByDefault() async throws {
        let rig = try makeRig(windows: [TestWindows.window("Doc", frame: savedFrame)], enabled: false)
        #expect(!rig.coordinator.isSpacesEnabled)
        try await rig.coordinator.saveLayoutNow()
        #expect(rig.spaces.callCount == 0)
        #expect(rig.repository.saved.first?.pinnedLayout?.windows.map(\.spaceIndex) == [nil])
    }

    @Test("saving keeps windows on other desktops, with their desktop number")
    func saveIncludesOtherDesktops() async throws {
        let spaces = FakeSpacesProvider(TestSpaces.snapshot(offSpace: [offSpace(id: 7, frame: awayFrame)]))
        let rig = try makeRig(windows: [TestWindows.window("Doc", frame: savedFrame)], spaces: spaces)
        try await rig.coordinator.saveLayoutNow()
        #expect(rig.repository.saved.first?.pinnedLayout?.windows.map(\.spaceIndex) == [1, 2])
    }

    @Test("if desktops can't be read, saving works as if Spaces support were off")
    func unreadableFallsBack() async throws {
        let rig = try makeRig(windows: [TestWindows.window("Doc", frame: savedFrame)], spaces: FakeSpacesProvider(nil))
        try await rig.coordinator.saveLayoutNow()
        #expect(rig.repository.saved.first?.pinnedLayout?.windows.map(\.spaceIndex) == [nil])
    }

    @Test("a window saved on desktop 2 waits while desktop 1 is showing")
    func waits() async throws {
        let restorer = FakeWindowRestorer(
            windows: [TestWindows.window("Doc", frame: awayFrame)], runningBundleIDs: ["com.example.app"]
        )
        let rig = try makeRig(layout: [record(onDesktop: 2)], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        #expect(restorer.session.appliedBatches.flatMap { $0 }.isEmpty)
        #expect(rig.coordinator.pendingSpaceRestore?.records.count == 1)
        #expect(rig.coordinator.lastRestoreSummary == "Restored 0 windows · 1 window on other desktops")
    }

    @Test("switching to desktop 2 puts that window back")
    func catchesUp() async throws {
        let restorer = FakeWindowRestorer(
            windows: [TestWindows.window("Doc", frame: awayFrame)], runningBundleIDs: ["com.example.app"]
        )
        let rig = try makeRig(layout: [record(onDesktop: 2)], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        rig.spaces.set(TestSpaces.snapshot(officeShowing: 102))
        rig.coordinator.activeSpaceChanged()
        await rig.coordinator.pendingCatchUp?.value
        #expect(restorer.session.appliedBatches.last?.map(\.target) == [savedFrame])
        #expect(rig.coordinator.pendingSpaceRestore == nil)
        #expect(rig.coordinator.lastRestoreSummary == "This desktop: Restored 1 window")
    }

    @Test("after the displays change, waiting windows are forgotten")
    func staleAfterReconfiguration() async throws {
        let restorer = FakeWindowRestorer(
            windows: [TestWindows.window("Doc", frame: awayFrame)], runningBundleIDs: ["com.example.app"]
        )
        let rig = try makeRig(layout: [record(onDesktop: 2)], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        rig.coordinator.send(.reconfigurationBegan)
        rig.coordinator.send(.settled(displays))
        rig.spaces.set(TestSpaces.snapshot(officeShowing: 102))
        rig.coordinator.activeSpaceChanged()
        await rig.coordinator.pendingCatchUp?.value
        #expect(rig.coordinator.pendingSpaceRestore == nil)
    }

    @Test("turning Spaces support off forgets waiting windows and is remembered")
    func turningOff() async throws {
        let storage = InMemoryPreferenceStorage()
        let rig = try makeRig(layout: [record(onDesktop: 2)], restorer: FakeWindowRestorer(
            windows: [TestWindows.window("Doc", frame: awayFrame)], runningBundleIDs: ["com.example.app"]
        ))
        try await rig.coordinator.restoreLayout()
        rig.coordinator.setSpacesEnabled(false)
        #expect(rig.coordinator.pendingSpaceRestore == nil)
        let preferences = Preferences(storage: storage)
        preferences.setSpacesEnabled(true)
        #expect(Preferences(storage: storage).isSpacesEnabled)
    }
}
