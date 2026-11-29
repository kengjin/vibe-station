import Foundation
import Testing
import VibeCore
@testable import VibeStation

/// Only one restore may move windows at a time.
@MainActor
@Suite("One restore at a time")
struct RestoreExclusionTests {
    private let displays = [TestDisplays.laptop, TestDisplays.office]
    private let savedFrame = Rect(x: 100, y: 100, width: 800, height: 600)

    private func makeCoordinator(
        launcher: FakeAppLauncher,
        restorer: FakeWindowRestorer
    ) throws -> AppCoordinator {
        let windows = [
            TestWindows.window("Main", frame: savedFrame),
            TestWindows.window("Inbox", bundleID: "com.example.mail", frame: savedFrame),
        ]
        let layout = LayoutBuilder.build(
            from: windows, displays: displays, filter: LayoutFilter(), capturedAt: Date()
        )
        let office = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: displays))
            .withLayout(layout)
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: InMemoryLocationRepository(locations: [office]),
            windowRestorer: restorer,
            appLauncher: launcher,
            preferences: Preferences(storage: InMemoryPreferenceStorage()),
            secondPassDelay: .milliseconds(1),
            accessibility: FakeAccessibility(),
            settleDelay: .seconds(60),
            startObserving: false
        )
        coordinator.start()
        return coordinator
    }

    @Test("a second restore while one is running is refused")
    func secondManualRefused() async throws {
        let box = CoordinatorBox()
        let refused = ResultBox()
        // The mail app isn't running, so the first restore launches it and this runs mid-restore.
        let launcher = FakeAppLauncher {
            guard let coordinator = box.coordinator else { return }
            do throws(CoordinatorError) {
                try await coordinator.restoreLayout()
            } catch {
                refused.error = error
            }
        }
        let restorer = FakeWindowRestorer(windows: [], runningBundleIDs: ["com.example.app"])
        let coordinator = try makeCoordinator(launcher: launcher, restorer: restorer)
        box.coordinator = coordinator
        try await coordinator.restoreLayout()
        #expect(refused.error == .restoreInProgress)
        #expect(restorer.openCount == 2) // the first restore's two reads only
    }

    @Test("an auto-restore requested mid-restore waits, then runs")
    func autoRestoreWaits() async throws {
        let box = CoordinatorBox()
        let opensDuringFirst = ResultBox()
        let restorer = FakeWindowRestorer(windows: [], runningBundleIDs: ["com.example.app"])
        let launcher = FakeAppLauncher {
            guard let coordinator = box.coordinator, opensDuringFirst.count == nil else { return }
            // Unplug and replug mid-restore: an auto-restore is queued.
            coordinator.send(.reconfigurationBegan)
            coordinator.send(.settled([TestDisplays.laptop]))
            coordinator.send(.reconfigurationBegan)
            coordinator.send(.settled(displays))
            await Task.yield()
            opensDuringFirst.count = restorer.openCount
        }
        let coordinator = try makeCoordinator(launcher: launcher, restorer: restorer)
        box.coordinator = coordinator
        await #expect(throws: CoordinatorError.locationChanged) {
            try await coordinator.restoreLayout()
        }
        await coordinator.pendingAutoRestore?.value
        #expect(opensDuringFirst.count == 1)
        #expect(restorer.openCount > 1)
        #expect(!coordinator.isRestoring)
    }
}

@MainActor
private final class CoordinatorBox {
    weak var coordinator: AppCoordinator?
}

@MainActor
private final class ResultBox {
    var error: CoordinatorError?
    var count: Int?
}
