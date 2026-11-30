import AppKit
import Sparkle

/// Software updates through Sparkle, with its standard windows.
///
/// Vibe Station has no Dock icon, so an update found by a scheduled check could open
/// its window behind other apps and go unnoticed. Sparkle's "gentle reminders" let
/// it show that window only when the app is in front; otherwise the update waits as
/// "Update to X…" in the menu until the user picks it.
@MainActor
final class SparkleUpdateService: NSObject, UpdateService {
    private static let feedKey = "SUFeedURL"
    private static let publicKeyKey = "SUPublicEDKey"

    private(set) var pendingUpdateVersion: String?
    var onChange: (@MainActor () -> Void)?

    private let bundle: Bundle
    private let isTestHost: Bool
    private var controller: SPUStandardUpdaterController?
    private var observations: [NSKeyValueObservation] = []

    init(bundle: Bundle = .main, isTestHost: Bool = false) {
        self.bundle = bundle
        self.isTestHost = isTestHost
    }

    var canCheckForUpdates: Bool {
        controller?.updater.canCheckForUpdates ?? false
    }

    var checksAutomatically: Bool {
        controller?.updater.automaticallyChecksForUpdates ?? false
    }

    var lastCheckDate: Date? {
        controller?.updater.lastUpdateCheckDate
    }

    func start() throws(UpdateServiceError) {
        guard !isTestHost, Self.isConfigured(bundle.infoDictionary) else { throw .notConfigured }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self
        )
        do {
            try controller.updater.start()
        } catch {
            throw .failedToStart(error.localizedDescription)
        }
        self.controller = controller
        observe(controller.updater)
    }

    func checkForUpdates() {
        // Bring the app forward so Sparkle's window isn't hidden behind the active app.
        NSApplication.shared.activate()
        controller?.checkForUpdates(nil)
    }

    func setChecksAutomatically(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
    }

    /// True when Info.plist names a feed and a signing key. An empty key means the
    /// build was made without one (see SPARKLE_PUBLIC_KEY in project.yml).
    static func isConfigured(_ info: [String: Any]?) -> Bool {
        [feedKey, publicKeyKey].allSatisfy { key in
            guard let value = info?[key] as? String else { return false }
            return !value.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func observe(_ updater: SPUUpdater) {
        let changed: @Sendable (SPUUpdater, Any) -> Void = { [weak self] _, _ in
            Task { @MainActor in self?.onChange?() }
        }
        observations = [
            updater.observe(\.canCheckForUpdates, changeHandler: changed),
            updater.observe(\.automaticallyChecksForUpdates, changeHandler: changed),
            updater.observe(\.lastUpdateCheckDate, changeHandler: changed),
        ]
    }

    private func setPending(_ version: String?) {
        pendingUpdateVersion = version
        onChange?()
    }
}

extension SparkleUpdateService: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    /// Let Sparkle show a scheduled update only when the app is already in front.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate, !state.userInitiated else { return }
        setPending(update.displayVersionString)
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate _: SUAppcastItem) {
        setPending(nil)
    }

    func standardUserDriverWillFinishUpdateSession() {
        setPending(nil)
    }
}
