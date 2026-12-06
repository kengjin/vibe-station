import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("Restore layout")
struct RestoreLayoutTests {
    private let displays = [TestDisplays.laptop, TestDisplays.office]
    private let savedFrame = Rect(x: 100, y: 100, width: 800, height: 600)
    private let otherFrame = Rect(x: 300, y: 300, width: 500, height: 400)

    private struct Rig {
        let coordinator: AppCoordinator
        let repository: InMemoryLocationRepository
        let restorer: FakeWindowRestorer
        let accessibility: FakeAccessibility
    }

    /// Saves `savedWindows` as the layout (when non-empty), then restores against `restorer`.
    private func makeRig(
        saved savedWindows: [WindowSnapshot] = [],
        restorer: FakeWindowRestorer,
        granted: Bool = true
    ) async throws -> Rig {
        let location = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: displays))
        let repository = InMemoryLocationRepository(locations: [location])
        let accessibility = FakeAccessibility(isGranted: true)
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: repository,
            windowProvider: FakeWindowProvider(savedWindows),
            windowRestorer: restorer,
            secondPassDelay: .milliseconds(1),
            accessibility: accessibility,
            startObserving: false
        )
        coordinator.start()
        if !savedWindows.isEmpty {
            try await coordinator.saveLayoutNow()
        }
        accessibility.isGranted = granted
        coordinator.refreshAccessibility()
        return Rig(coordinator: coordinator, repository: repository, restorer: restorer, accessibility: accessibility)
    }

    private func moved(_ window: WindowSnapshot, to frame: Rect) -> WindowSnapshot {
        TestWindows.window(window.title, bundleID: window.bundleID, index: window.indexInApp, frame: frame)
    }

    private let running: Set<String> = ["com.example.app"]

    @Test("restoring with no saved layout is refused")
    func noLayout() async throws {
        let rig = try await makeRig(restorer: FakeWindowRestorer())
        #expect(!rig.coordinator.canRestoreLayout)
        await #expect(throws: CoordinatorError.noSavedLayout) {
            try await rig.coordinator.restoreLayout()
        }
        #expect(rig.restorer.openCount == 0)
    }

    @Test("restoring without Accessibility access is refused")
    func notGranted() async throws {
        let main = TestWindows.window("Main", frame: savedFrame)
        let rig = try await makeRig(saved: [main], restorer: FakeWindowRestorer(), granted: false)
        #expect(!rig.coordinator.canRestoreLayout)
        await #expect(throws: CoordinatorError.accessibilityNeeded) {
            try await rig.coordinator.restoreLayout()
        }
        #expect(rig.restorer.openCount == 0)
    }

    @Test("a session permission failure maps to accessibilityNeeded")
    func sessionNotGranted() async throws {
        let main = TestWindows.window("Main", frame: savedFrame)
        let restorer = FakeWindowRestorer(error: .accessibilityNotGranted)
        let rig = try await makeRig(saved: [main], restorer: restorer)
        #expect(rig.coordinator.canRestoreLayout)
        rig.accessibility.isGranted = false
        await #expect(throws: CoordinatorError.accessibilityNeeded) {
            try await rig.coordinator.restoreLayout()
        }
        #expect(!rig.coordinator.isAccessibilityGranted)
        #expect(!rig.coordinator.isRestoring)
    }

    @Test("a window that was moved away is moved back")
    func happyPath() async throws {
        let main = TestWindows.window("Main", frame: savedFrame)
        let restorer = FakeWindowRestorer(windows: [moved(main, to: otherFrame)], runningBundleIDs: running)
        let rig = try await makeRig(saved: [main], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        let batch = try #require(restorer.session.appliedBatches.first)
        #expect(batch.map(\.target) == [savedFrame])
        #expect(rig.coordinator.lastRestoreSummary?.hasPrefix("Restored 1 window") == true)
        #expect(!rig.coordinator.isRestoring)
    }

    @Test("the second pass retries only moves that didn't land")
    func secondPass() async throws {
        let first = TestWindows.window("First", frame: savedFrame)
        let second = TestWindows.window("Second", index: 1, frame: Rect(x: 900, y: 100, width: 600, height: 500))
        let script: [[MoveOutcome]] = [[.moved, .mismatch(actual: otherFrame)], [.moved]]
        let restorer = FakeWindowRestorer(
            windows: [moved(first, to: otherFrame), moved(second, to: otherFrame)],
            runningBundleIDs: running,
            script: script
        )
        let rig = try await makeRig(saved: [first, second], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        let batches = restorer.session.appliedBatches
        #expect(batches.count == 2)
        #expect(batches[0].count == 2)
        #expect(batches[1] == [batches[0][1]])
        #expect(rig.coordinator.lastRestoreSummary?.hasPrefix("Restored 2 windows") == true)
    }

    @Test("a window still off after the second pass is counted as not moved")
    func secondPassStillFails() async throws {
        let main = TestWindows.window("Main", frame: savedFrame)
        let restorer = FakeWindowRestorer(
            windows: [moved(main, to: otherFrame)],
            runningBundleIDs: running,
            script: [[.mismatch(actual: otherFrame)]]
        )
        let rig = try await makeRig(saved: [main], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        #expect(restorer.session.appliedBatches.count == 2)
        #expect(rig.coordinator.lastRestoreSummary?.contains("1 couldn't be moved") == true)
    }

    @Test("a window already in place produces no move")
    func alreadyInPlace() async throws {
        let main = TestWindows.window("Main", frame: savedFrame)
        let restorer = FakeWindowRestorer(windows: [main], runningBundleIDs: running)
        let rig = try await makeRig(saved: [main], restorer: restorer)
        try await rig.coordinator.restoreLayout()
        #expect(restorer.session.appliedBatches.flatMap { $0 }.isEmpty)
        let summary = try #require(rig.coordinator.lastRestoreSummary)
        #expect(summary.contains("1 already in place"))
    }

    @Test("restoring never writes to the repository")
    func noWrites() async throws {
        let main = TestWindows.window("Main", frame: savedFrame)
        let restorer = FakeWindowRestorer(windows: [moved(main, to: otherFrame)], runningBundleIDs: running)
        let rig = try await makeRig(saved: [main], restorer: restorer)
        let before = rig.repository.saved
        rig.repository.setSaveError(.unwritable("must not be called"))
        try await rig.coordinator.restoreLayout()
        #expect(rig.repository.saved == before)
    }
}
