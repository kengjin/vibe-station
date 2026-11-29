import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("AppCoordinator")
struct AppCoordinatorTests {
    private let settle = Duration.milliseconds(20)

    private func makeCoordinator(
        displays: [DisplayInfo],
        repository: InMemoryLocationRepository = InMemoryLocationRepository()
    ) -> (AppCoordinator, FakeDisplayProvider) {
        let provider = FakeDisplayProvider(displays)
        let coordinator = AppCoordinator(
            displayProvider: provider,
            repository: repository,
            accessibility: FakeAccessibility(),
            settleDelay: settle,
            startObserving: false
        )
        return (coordinator, provider)
    }

    private func savedLocation(_ name: String, displays: [DisplayInfo]) throws -> Location {
        try Location.make(name: name, fingerprint: LocationFingerprint(displays: displays))
    }

    @Test("known displays show the saved location")
    func startKnown() throws {
        let office = try savedLocation("Office", displays: [TestDisplays.laptop, TestDisplays.office])
        let (coordinator, _) = makeCoordinator(
            displays: [TestDisplays.laptop, TestDisplays.office],
            repository: InMemoryLocationRepository(locations: [office])
        )
        coordinator.start()
        #expect(coordinator.menuStatus == .known(name: "Office"))
        #expect(coordinator.currentLocationName == "Office")
        #expect(coordinator.currentDisplays.count == 2)
    }

    @Test("unknown displays show a new location")
    func startUnknown() {
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop])
        coordinator.start()
        #expect(coordinator.menuStatus == .newLocation(displayCount: 1))
    }

    @Test("naming saves to the repository and becomes known")
    func naming() throws {
        let repository = InMemoryLocationRepository()
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop], repository: repository)
        coordinator.start()
        try coordinator.nameCurrentLocation("Home")
        #expect(repository.saved.map(\.name) == ["Home"])
        #expect(coordinator.menuStatus == .known(name: "Home"))
    }

    @Test("a failed save throws and leaves the status unchanged")
    func namingFails() {
        let repository = InMemoryLocationRepository(saveError: .unwritable("disk full"))
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop], repository: repository)
        coordinator.start()
        #expect(throws: CoordinatorError.saveFailed(.unwritable("disk full"))) {
            try coordinator.nameCurrentLocation("Home")
        }
        #expect(coordinator.menuStatus == .newLocation(displayCount: 1))
        #expect(repository.saved.isEmpty)
    }

    @Test("an invalid name is rejected")
    func invalidName() {
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop])
        coordinator.start()
        #expect(throws: CoordinatorError.invalidName(.emptyName)) {
            try coordinator.nameCurrentLocation("   ")
        }
    }

    @Test("naming is refused when there is nothing to name")
    func notReady() throws {
        let home = try savedLocation("Home", displays: [TestDisplays.laptop])
        let (coordinator, _) = makeCoordinator(
            displays: [TestDisplays.laptop],
            repository: InMemoryLocationRepository(locations: [home])
        )
        coordinator.start()
        #expect(throws: CoordinatorError.notReadyToName) {
            try coordinator.nameCurrentLocation("Again")
        }
    }

    @Test("a load failure sets lastError and the app still runs")
    func loadFailure() {
        let repository = InMemoryLocationRepository(loadError: .corrupt("bad json"))
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop], repository: repository)
        coordinator.start()
        #expect(coordinator.lastError != nil)
        #expect(coordinator.menuStatus == .newLocation(displayCount: 1))
    }

    @Test("an unreadable store is moved aside before anything is saved")
    func unreadableSetAside() throws {
        let repository = InMemoryLocationRepository(loadError: .corrupt("bad json"))
        repository.setSetAsideResult(.success("locations.json.unreadable-x"))
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop], repository: repository)
        coordinator.start()
        #expect(repository.setAsideCount == 1)
        #expect(coordinator.lastError?.contains("locations.json.unreadable-x") == true)
        try coordinator.nameCurrentLocation("Home")
        #expect(repository.saveCount == 1)
    }

    @Test("if the unreadable store can't be moved aside, nothing is ever saved over it")
    func unreadableProtected() {
        let repository = InMemoryLocationRepository(loadError: .corrupt("bad json"))
        repository.setSetAsideResult(.failure(.unwritable("read-only volume")))
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop], repository: repository)
        coordinator.start()
        #expect(throws: CoordinatorError.storeUnreadable) {
            try coordinator.nameCurrentLocation("Home")
        }
        #expect(repository.saveCount == 0)
    }

    @Test("a reconfiguration shows detecting, then settles on the new displays")
    func reconfigurationSettles() async throws {
        let office = try savedLocation("Office", displays: [TestDisplays.laptop, TestDisplays.office])
        let (coordinator, provider) = makeCoordinator(
            displays: [TestDisplays.laptop, TestDisplays.office],
            repository: InMemoryLocationRepository(locations: [office])
        )
        coordinator.start()
        #expect(coordinator.menuStatus == .known(name: "Office"))

        provider.set([TestDisplays.laptop])
        coordinator.send(.reconfigurationBegan)
        #expect(coordinator.menuStatus == .detecting)

        try await Task.sleep(for: .milliseconds(150))
        #expect(coordinator.menuStatus == .newLocation(displayCount: 1))
        #expect(coordinator.currentDisplays == [TestDisplays.laptop])
    }

    @Test("starting twice does not reload or reset")
    func startIsIdempotent() {
        let (coordinator, _) = makeCoordinator(displays: [TestDisplays.laptop])
        coordinator.start()
        coordinator.start()
        #expect(coordinator.menuStatus == .newLocation(displayCount: 1))
    }
}
