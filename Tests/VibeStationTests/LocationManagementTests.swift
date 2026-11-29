import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("Location management")
struct LocationManagementTests {
    private let officeDisplays = [TestDisplays.laptop, TestDisplays.office]

    private struct Rig {
        let coordinator: AppCoordinator
        let repository: InMemoryLocationRepository
        let office: Location
        let laptop: Location
    }

    private func makeRig() throws -> Rig {
        let office = try Location.make(name: "Office", fingerprint: LocationFingerprint(displays: officeDisplays))
        let laptop = try Location.make(
            name: "Laptop",
            fingerprint: LocationFingerprint(displays: [TestDisplays.laptop])
        )
        let repository = InMemoryLocationRepository(locations: [office, laptop])
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(officeDisplays),
            repository: repository,
            preferences: Preferences(storage: InMemoryPreferenceStorage()),
            accessibility: FakeAccessibility(),
            startObserving: false
        )
        coordinator.start()
        return Rig(coordinator: coordinator, repository: repository, office: office, laptop: laptop)
    }

    @Test("locations are listed alphabetically with the current one marked")
    func listing() throws {
        let rig = try makeRig()
        #expect(rig.coordinator.sortedLocations.map(\.name) == ["Laptop", "Office"])
        #expect(rig.coordinator.currentLocationID == rig.office.id)
    }

    @Test("renaming the current location updates the menu bar and the store")
    func renameCurrent() throws {
        let rig = try makeRig()
        try rig.coordinator.renameLocation(rig.office.id, to: "Home desk")
        #expect(rig.coordinator.menuStatus == .known(name: "Home desk"))
        #expect(rig.repository.saved.map(\.name) == ["Home desk", "Laptop"])
    }

    @Test("renaming to a name that's taken is refused")
    func renameDuplicate() throws {
        let rig = try makeRig()
        #expect(throws: CoordinatorError.duplicateName("laptop")) {
            try rig.coordinator.renameLocation(rig.office.id, to: "laptop")
        }
        #expect(rig.repository.saveCount == 0)
    }

    @Test("a failed save leaves the name unchanged")
    func renameSaveFails() throws {
        let rig = try makeRig()
        rig.repository.setSaveError(.unwritable("disk full"))
        #expect(throws: CoordinatorError.saveFailed(.unwritable("disk full"))) {
            try rig.coordinator.renameLocation(rig.office.id, to: "Elsewhere")
        }
        #expect(rig.coordinator.menuStatus == .known(name: "Office"))
    }

    @Test("deleting another location keeps the current one")
    func deleteOther() throws {
        let rig = try makeRig()
        try rig.coordinator.deleteLocation(rig.laptop.id)
        #expect(rig.repository.saved.map(\.name) == ["Office"])
        #expect(rig.coordinator.menuStatus == .known(name: "Office"))
    }

    @Test("deleting the current location makes it a new, unnamed location")
    func deleteCurrent() throws {
        let rig = try makeRig()
        try rig.coordinator.deleteLocation(rig.office.id)
        #expect(rig.coordinator.menuStatus == .newLocation(displayCount: 2))
        #expect(rig.coordinator.currentLocationID == nil)
    }

    @Test("deleting a location that's already gone fails")
    func deleteMissing() throws {
        let rig = try makeRig()
        #expect(throws: CoordinatorError.locationNotFound) {
            try rig.coordinator.deleteLocation(UUID())
        }
    }

    @Test("naming a new location with a taken name is refused")
    func nameDuplicate() throws {
        let rig = try makeRig()
        try rig.coordinator.deleteLocation(rig.office.id)
        #expect(throws: CoordinatorError.duplicateName("Laptop")) {
            try rig.coordinator.nameCurrentLocation("Laptop")
        }
    }
}
