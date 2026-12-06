import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("Save layout")
struct SaveLayoutTests {
    private let displays = [TestDisplays.laptop, TestDisplays.office]
    private let savedAt = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Rig {
        let coordinator: AppCoordinator
        let repository: InMemoryLocationRepository
        let windows: FakeWindowProvider
        let accessibility: FakeAccessibility
    }

    private func makeRig(
        known: Bool = true,
        windows: FakeWindowProvider = FakeWindowProvider(),
        granted: Bool = true,
        saveError: StoreError? = nil
    ) throws -> Rig {
        let locations = known
            ? try [Location.make(name: "Office", fingerprint: LocationFingerprint(displays: displays))]
            : []
        let repository = InMemoryLocationRepository(locations: locations, saveError: saveError)
        let accessibility = FakeAccessibility(isGranted: granted)
        let date = savedAt
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: repository,
            windowProvider: windows,
            accessibility: accessibility,
            now: { date },
            startObserving: false
        )
        coordinator.start()
        return Rig(coordinator: coordinator, repository: repository, windows: windows, accessibility: accessibility)
    }

    @Test("saving stores a pinned layout with only standard windows")
    func savesFiltered() async throws {
        let onSecond = TestWindows.window("Doc", frame: Rect(x: 1612, y: 100, width: 1000, height: 720))
        let provider = FakeWindowProvider([
            TestWindows.window("Main"),
            onSecond,
            TestWindows.window("Open", subrole: "AXDialog"),
            TestWindows.window("Tiny", frame: Rect(x: 10, y: 10, width: 20, height: 20)),
        ])
        let rig = try makeRig(windows: provider)
        try await rig.coordinator.saveLayoutNow()
        let layout = try #require(rig.repository.saved.first?.pinnedLayout)
        #expect(layout.capturedAt == savedAt)
        #expect(layout.windows.map(\.title).sorted() == ["Doc", "Main"])
        let doc = try #require(layout.windows.first { $0.title == "Doc" })
        #expect(doc.displayKey == TestDisplays.office.key)
        #expect(doc.frameInDisplay == Rect(x: 100, y: 100, width: 1000, height: 720))
        #expect(rig.coordinator.currentPreferredLayout == layout)
        #expect(rig.coordinator.lastSaveSummary?.hasPrefix("Saved 2 windows from 1 apps") == true)
        #expect(!rig.coordinator.isSaving)
    }

    @Test("an unknown location can't be saved")
    func unknownLocation() async throws {
        let rig = try makeRig(known: false)
        await #expect(throws: CoordinatorError.notReadyToSave) {
            try await rig.coordinator.saveLayoutNow()
        }
        #expect(rig.repository.saved.isEmpty)
        #expect(rig.windows.callCount == 0)
        #expect(!rig.coordinator.canSaveLayout)
    }

    @Test("saving without Accessibility access is refused")
    func notGranted() async throws {
        let rig = try makeRig(granted: false)
        #expect(!rig.coordinator.canSaveLayout)
        await #expect(throws: CoordinatorError.accessibilityNeeded) {
            try await rig.coordinator.saveLayoutNow()
        }
        #expect(rig.windows.callCount == 0)
    }

    @Test("a provider permission failure maps to accessibilityNeeded")
    func providerNotGranted() async throws {
        let rig = try makeRig(windows: FakeWindowProvider(error: .accessibilityNotGranted))
        rig.accessibility.isGranted = false
        await #expect(throws: CoordinatorError.accessibilityNeeded) {
            try await rig.coordinator.saveLayoutNow()
        }
        #expect(!rig.coordinator.isAccessibilityGranted)
        #expect(!rig.coordinator.isSaving)
    }

    @Test("a refused read while the system still grants access keeps access")
    func refusedReadKeepsAccess() async throws {
        let rig = try makeRig(windows: FakeWindowProvider(error: .accessibilityNotGranted))
        await #expect(throws: CoordinatorError.accessibilityNeeded) {
            try await rig.coordinator.saveLayoutNow()
        }
        #expect(rig.coordinator.isAccessibilityGranted)
        #expect(rig.coordinator.canSaveLayout)
    }

    @Test("a provider read failure maps to windowReadFailed")
    func readFailed() async throws {
        let rig = try makeRig(windows: FakeWindowProvider(error: .readFailed("boom")))
        await #expect(throws: CoordinatorError.windowReadFailed) {
            try await rig.coordinator.saveLayoutNow()
        }
        #expect(rig.repository.saved.first?.pinnedLayout == nil)
    }

    @Test("a repository failure leaves the location unchanged")
    func repositoryFails() async throws {
        let rig = try makeRig(
            windows: FakeWindowProvider([TestWindows.window("Main")]),
            saveError: .unwritable("disk full")
        )
        await #expect(throws: CoordinatorError.saveFailed(.unwritable("disk full"))) {
            try await rig.coordinator.saveLayoutNow()
        }
        #expect(rig.coordinator.currentPreferredLayout == nil)
        #expect(rig.coordinator.lastSaveSummary == nil)
    }

    @Test("requesting access calls the permission")
    func requestsAccess() throws {
        let rig = try makeRig(granted: false)
        rig.coordinator.requestAccessibility()
        #expect(rig.accessibility.requestCount == 1)
    }

    @Test("refreshing picks up a newly granted permission")
    func refresh() throws {
        let rig = try makeRig(granted: false)
        rig.accessibility.isGranted = true
        rig.coordinator.refreshAccessibility()
        #expect(rig.coordinator.isAccessibilityGranted)
        #expect(rig.coordinator.canSaveLayout)
    }
}
