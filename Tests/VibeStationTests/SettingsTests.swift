import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("Excluded apps")
struct ExcludedAppsTests {
    private let displays = [TestDisplays.laptop, TestDisplays.office]

    private func makeCoordinator(
        windows: [WindowSnapshot] = [],
        storage: InMemoryPreferenceStorage = InMemoryPreferenceStorage(),
        repository: InMemoryLocationRepository? = nil
    ) throws -> (AppCoordinator, InMemoryLocationRepository) {
        let office = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: displays))
        let repository = repository ?? InMemoryLocationRepository(locations: [office])
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: repository,
            windowProvider: FakeWindowProvider(windows),
            preferences: Preferences(storage: storage),
            accessibility: FakeAccessibility(),
            startObserving: false
        )
        coordinator.start()
        return (coordinator, repository)
    }

    @Test("excluded apps' windows aren't saved")
    func notSaved() async throws {
        let windows = [
            TestWindows.window("Keep", bundleID: "com.keep"),
            TestWindows.window("Skip", bundleID: "com.skip"),
        ]
        let (coordinator, repository) = try makeCoordinator(windows: windows)
        coordinator.setExcludedApps(["com.skip"])
        try await coordinator.saveLayoutNow()
        #expect(repository.saved.first?.pinnedLayout?.windows.map(\.bundleID) == ["com.keep"])
    }

    @Test("the list is cleaned and remembered across launches")
    func persisted() throws {
        let storage = InMemoryPreferenceStorage()
        let (first, _) = try makeCoordinator(storage: storage)
        first.setExcludedApps(["com.b", " com.a ", "com.b", ""])
        #expect(first.excludedApps == ["com.a", "com.b"])
        let (second, _) = try makeCoordinator(storage: storage)
        #expect(second.excludedApps == ["com.a", "com.b"])
    }

    @Test("Vibe Station itself is always excluded, without showing in the list")
    func selfExcluded() throws {
        let (coordinator, _) = try makeCoordinator()
        #expect(coordinator.layoutFilter.excludedBundleIDs.contains(VibeCore.bundleID))
        #expect(coordinator.excludedApps.isEmpty)
    }
}

@MainActor
@Suite("Export and import")
struct ExportImportTests {
    private let displays = [TestDisplays.laptop, TestDisplays.office]

    private func makeCoordinator(_ locations: [Location]) -> (AppCoordinator, InMemoryLocationRepository) {
        let repository = InMemoryLocationRepository(locations: locations)
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: repository,
            preferences: Preferences(storage: InMemoryPreferenceStorage()),
            accessibility: FakeAccessibility(),
            startObserving: false
        )
        coordinator.start()
        return (coordinator, repository)
    }

    @Test("an export imports into another install unchanged")
    func roundTrip() throws {
        // Whole seconds: the JSON format stores dates to the second.
        let office = try Location.make(
            name: "Office",
            fingerprint: LocationFingerprint(displays: displays),
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let (source, _) = makeCoordinator([office])
        let data = try source.exportLocations()
        let (target, repository) = makeCoordinator([])
        let result = try target.importLocations(from: data)
        #expect(result.added == 1)
        #expect(repository.saved == [office])
        #expect(target.menuStatus == .known(name: "Office"))
    }

    @Test("a bad file is refused and nothing changes")
    func badFile() throws {
        let office = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: displays))
        let (coordinator, repository) = makeCoordinator([office])
        #expect(throws: CoordinatorError.importFailed) {
            try coordinator.importLocations(from: Data("nope".utf8))
        }
        #expect(repository.saveCount == 0)
    }

    @Test("a file that's too large is refused before decoding")
    func tooLarge() throws {
        let (coordinator, _) = makeCoordinator([])
        let huge = Data(count: AppCoordinator.maxImportBytes + 1)
        #expect(throws: CoordinatorError.importTooLarge) {
            try coordinator.importLocations(from: huge)
        }
    }
}

/// A login item that records requests.
@MainActor
private final class FakeLoginItem: LoginItemService {
    var status: LoginItemStatus = .disabled
    var failure: String?

    func register() throws {
        if let failure {
            throw FakeError(message: failure)
        }
        status = .enabled
    }

    func unregister() throws {
        status = .disabled
    }

    struct FakeError: Error, LocalizedError {
        let message: String
        var errorDescription: String? {
            message
        }
    }
}

@MainActor
@Suite("Launch at login")
struct LaunchAtLoginTests {
    @Test("turning it on registers the login item")
    func enable() {
        let service = FakeLoginItem()
        let model = LoginItemModel(service: service)
        model.setEnabled(true)
        #expect(model.isEnabled)
        #expect(model.message == nil)
        model.setEnabled(false)
        #expect(!model.isEnabled)
    }

    @Test("a failure is shown and the switch stays off")
    func failure() {
        let service = FakeLoginItem()
        service.failure = "Operation not permitted"
        let model = LoginItemModel(service: service)
        model.setEnabled(true)
        #expect(!model.isEnabled)
        #expect(model.message?.contains("Operation not permitted") == true)
    }

    @Test("needing approval in System Settings is explained")
    func approval() {
        let service = FakeLoginItem()
        service.status = .requiresApproval
        let model = LoginItemModel(service: service)
        #expect(model.message?.contains("Login Items") == true)
    }
}
