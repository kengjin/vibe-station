import Foundation
import Testing
import VibeCore
@testable import VibeStation

@MainActor
@Suite("Diagnostics export")
struct DiagnosticsExportTests {
    private func makeCoordinator(accessibility: FakeAccessibility) throws -> AppCoordinator {
        let displays = [TestDisplays.laptop]
        let location = try Location.make(name: "Desk", fingerprint: LocationFingerprint(displays: displays))
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: InMemoryLocationRepository(locations: [location]),
            preferences: Preferences(storage: InMemoryPreferenceStorage()),
            accessibility: accessibility,
            startObserving: false
        )
        coordinator.start()
        return coordinator
    }

    @Test("the snapshot shows both the app's and the system's view of Accessibility")
    func snapshotShowsStaleAccess() throws {
        let accessibility = FakeAccessibility(isGranted: false)
        let coordinator = try makeCoordinator(accessibility: accessibility)
        accessibility.isGranted = true
        let snapshot = coordinator.diagnosticSnapshot()
        #expect(snapshot.isAccessibilityGranted == false)
        #expect(snapshot.isAccessibilityTrusted)
        #expect(snapshot.tracker.currentLocation?.name == "Desk")
        #expect(snapshot.liveDisplays == [TestDisplays.laptop])
        #expect(snapshot.appVersion == AppVersion.current)
    }

    @Test("the Mac model is read from the system")
    func hardwareModel() {
        let model = AppCoordinator.hardwareModel()
        #expect(!model.isEmpty)
        #expect(model != "unknown")
    }

    @Test("the default file name carries the date")
    func fileName() throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z"))
        let name = DiagnosticsExport.defaultFileName(at: date)
        #expect(name.hasPrefix("Vibe Station Diagnostics 2026-12-0"))
        #expect(name.hasSuffix(".txt"))
    }

    @Test("app log lines reach the diagnostic file")
    func logReachesFile() {
        let marker = "marker-\(UUID().uuidString)"
        AppLog(category: "Test").notice(marker)
        AppLog(category: "Test").debug("debug-\(marker)")
        let contents = AppLog.file.contents()
        #expect(contents.contains("[notice] [Test] \(marker)"))
        #expect(!contents.contains("debug-\(marker)"))
        #expect(AppLog.file.url.path.contains("VibeStationTestLogs"))
    }
}
