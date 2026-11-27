import Foundation
import VibeCore

/// Running the restore pipeline and reading windows, off the main actor.
extension AppCoordinator {
    func runRestore(
        layout: Layout,
        generation: Int,
        launchApps: Bool = true
    ) async throws(CoordinatorError) -> RestoreReport {
        let runner = RestoreRunner(
            restorer: windowRestorer,
            launcher: appLauncher,
            displays: tracker.currentDisplays,
            filter: layoutFilter,
            secondPassDelay: secondPassDelay,
            spaces: isSpacesEnabled ? spacesProvider : nil,
            launchApps: launchApps
        )
        let stillCurrent: @Sendable () async -> Bool = { [weak self] in
            await MainActor.run { self?.tracker.generation == generation }
        }
        let result = await Task.detached { await runner.run(layout, stillCurrent: stillCurrent) }.value
        switch result {
        case let .success(report):
            return report
        case .failure(.abandoned):
            Self.log.notice("Restore abandoned: displays changed")
            throw .locationChanged
        case .failure(.read(.accessibilityNotGranted)):
            markAccessibilityLost()
            throw .accessibilityNeeded
        case let .failure(.read(.readFailed(message))):
            Self.log.error("Restore failed: \(message, privacy: .public)")
            throw .windowReadFailed
        }
    }

    func readWindows() async throws(CoordinatorError) -> [WindowSnapshot] {
        let provider = windowProvider
        let result = await Task.detached { () -> Result<[WindowSnapshot], WindowReadError> in
            do throws(WindowReadError) {
                return try .success(provider.snapshot())
            } catch {
                return .failure(error)
            }
        }.value
        switch result {
        case let .success(snapshots):
            return snapshots
        case .failure(.accessibilityNotGranted):
            markAccessibilityLost()
            throw .accessibilityNeeded
        case let .failure(.readFailed(message)):
            Self.log.error("Reading windows failed: \(message, privacy: .public)")
            throw .windowReadFailed
        }
    }
}
