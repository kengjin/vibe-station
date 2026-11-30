import Foundation
import Testing
@testable import VibeStation

/// An updater that records requests instead of reaching the network.
@MainActor
private final class FakeUpdateService: UpdateService {
    var canCheckForUpdates = true
    var checksAutomatically = false
    var lastCheckDate: Date?
    var pendingUpdateVersion: String?
    var onChange: (@MainActor () -> Void)?
    var startFailure: UpdateServiceError?
    private(set) var checkCount = 0
    private(set) var startCount = 0

    func start() throws(UpdateServiceError) {
        startCount += 1
        if let startFailure {
            throw startFailure
        }
    }

    func checkForUpdates() {
        checkCount += 1
    }

    func setChecksAutomatically(_ enabled: Bool) {
        checksAutomatically = enabled
    }

    /// Simulates the updater changing state on its own, e.g. a scheduled check finding an update.
    func announce() {
        onChange?()
    }
}

@MainActor
@Suite("Software updates")
struct UpdatesModelTests {
    @Test("starts the updater and checks when asked")
    func checkNow() {
        let service = FakeUpdateService()
        let model = UpdatesModel(service: service)
        #expect(service.startCount == 1)
        #expect(model.isAvailable)
        #expect(model.message == nil)
        model.checkNow()
        #expect(service.checkCount == 1)
    }

    @Test("an updater that can't start explains why and never checks")
    func startFailure() {
        let service = FakeUpdateService()
        service.startFailure = .notConfigured
        let model = UpdatesModel(service: service)
        #expect(!model.isAvailable)
        #expect(!model.canCheck)
        #expect(model.message != nil)
        model.checkNow()
        #expect(service.checkCount == 0)
    }

    @Test("a Sparkle start error is shown with its reason")
    func sparkleFailure() {
        let service = FakeUpdateService()
        service.startFailure = .failedToStart("bad feed")
        let model = UpdatesModel(service: service)
        #expect(model.message?.contains("bad feed") == true)
    }

    @Test("checking is off while a check is already running")
    func busy() {
        let service = FakeUpdateService()
        service.canCheckForUpdates = false
        let model = UpdatesModel(service: service)
        #expect(!model.canCheck)
        model.checkNow()
        #expect(service.checkCount == 0)
        service.canCheckForUpdates = true
        service.announce()
        #expect(model.canCheck)
    }

    @Test("the automatic-check switch goes to the updater")
    func automaticChecks() {
        let service = FakeUpdateService()
        let model = UpdatesModel(service: service)
        #expect(!model.checksAutomatically)
        model.setChecksAutomatically(true)
        #expect(service.checksAutomatically)
        #expect(model.checksAutomatically)
    }

    @Test("a waiting update shows in the menu until it's dealt with")
    func pendingUpdate() {
        let service = FakeUpdateService()
        let model = UpdatesModel(service: service)
        #expect(model.menuTitle == "Check for Updates…")
        service.pendingUpdateVersion = "0.4.0"
        service.announce()
        #expect(model.pendingVersion == "0.4.0")
        #expect(model.menuTitle == "Update to 0.4.0…")
        service.pendingUpdateVersion = nil
        service.announce()
        #expect(model.menuTitle == "Check for Updates…")
    }

    @Test("the last check time follows the updater")
    func lastChecked() {
        let service = FakeUpdateService()
        let model = UpdatesModel(service: service)
        #expect(model.lastChecked == nil)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        service.lastCheckDate = date
        service.announce()
        #expect(model.lastChecked == date)
    }
}

@MainActor
@Suite("Sparkle configuration")
struct SparkleConfigurationTests {
    private static let feed = "https://example.com/appcast.xml"

    @Test("needs both a feed and a public key")
    func configured() {
        #expect(SparkleUpdateService.isConfigured(["SUFeedURL": Self.feed, "SUPublicEDKey": "abc="]))
        #expect(!SparkleUpdateService.isConfigured(["SUFeedURL": Self.feed, "SUPublicEDKey": " "]))
        #expect(!SparkleUpdateService.isConfigured(["SUFeedURL": Self.feed]))
        #expect(!SparkleUpdateService.isConfigured(["SUFeedURL": Self.feed, "SUPublicEDKey": 42]))
        #expect(!SparkleUpdateService.isConfigured(nil))
    }

    @Test("never starts inside the test host")
    func skippedInTestHost() {
        let service = SparkleUpdateService(isTestHost: true)
        #expect(throws: UpdateServiceError.notConfigured) { try service.start() }
    }
}
