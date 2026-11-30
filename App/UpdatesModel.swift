import Foundation
import Observation
import os

/// Why the updater couldn't start.
enum UpdateServiceError: Error, Equatable, Sendable {
    /// The build has no update feed or signing key in its Info.plist.
    case notConfigured
    /// Sparkle refused to start, with its reason.
    case failedToStart(String)
}

/// Checks for and installs new versions. Sparkle in the app; a fake in tests.
@MainActor
protocol UpdateService: AnyObject {
    /// False while a check or an update is already under way.
    var canCheckForUpdates: Bool { get }
    var checksAutomatically: Bool { get }
    var lastCheckDate: Date? { get }
    /// A version a scheduled check found and is waiting to show, if any.
    var pendingUpdateVersion: String? { get }
    /// Called whenever any of the above changes.
    var onChange: (@MainActor () -> Void)? { get set }
    func start() throws(UpdateServiceError)
    func checkForUpdates()
    func setChecksAutomatically(_ enabled: Bool)
}

/// The "Check for Updates…" menu item and the Updates settings. The updater
/// is the source of truth, so its state is re-read whenever it changes.
@MainActor
@Observable
final class UpdatesModel {
    private(set) var isAvailable = false
    private(set) var canCheck = false
    private(set) var checksAutomatically = false
    private(set) var lastChecked: Date?
    private(set) var pendingVersion: String?
    /// Shown in Settings when updates can't work.
    private(set) var message: String?

    @ObservationIgnored private let service: any UpdateService
    @ObservationIgnored private let logger = Logger(subsystem: "dev.vibestation.VibeStation", category: "Updates")

    init(service: any UpdateService) {
        self.service = service
        service.onChange = { [weak self] in self?.refresh() }
        do {
            try service.start()
            isAvailable = true
        } catch {
            message = Self.describe(error)
            logger.error("Updater didn't start: \(String(describing: error), privacy: .public)")
        }
        refresh()
    }

    var menuTitle: String {
        pendingVersion.map { "Update to \($0)…" } ?? "Check for Updates…"
    }

    func checkNow() {
        guard canCheck else { return }
        service.checkForUpdates()
    }

    func setChecksAutomatically(_ enabled: Bool) {
        service.setChecksAutomatically(enabled)
        refresh()
    }

    private func refresh() {
        canCheck = isAvailable && service.canCheckForUpdates
        checksAutomatically = service.checksAutomatically
        lastChecked = service.lastCheckDate
        pendingVersion = service.pendingUpdateVersion
    }

    private static func describe(_ error: UpdateServiceError) -> String {
        switch error {
        case .notConfigured:
            "Updates aren't set up in this build. Download new versions from GitHub."
        case let .failedToStart(reason):
            "Updates are unavailable: \(reason)"
        }
    }
}
