import Foundation
import VibeCore

/// What one restore did.
struct RestoreReport: Sendable {
    let plan: RestorePlan
    let outcomes: [MoveOutcome]
    let launch: LaunchReport

    var summary: RestoreSummary {
        RestoreSummary(plan: plan, outcomes: outcomes, launch: launch)
    }
}

enum RestoreFailure: Error {
    case read(WindowReadError)
    /// The displays changed while the restore was running, so its targets are stale.
    case abandoned
}

/// The restore pipeline, run off the main actor:
/// plan → launch missing apps → re-plan → apply → second pass.
struct RestoreRunner: Sendable {
    let restorer: any WindowRestoring
    let launcher: any AppLaunching
    let displays: [DisplayInfo]
    let filter: LayoutFilter
    let secondPassDelay: Duration
    /// Nil when Spaces support is off: desktop numbers are then ignored.
    let spaces: (any SpacesProviding)?
    /// False for a desktop catch-up, which only moves windows of running apps.
    let launchApps: Bool

    /// `stillCurrent` is asked before every step that moves or launches anything.
    func run(
        _ layout: Layout,
        stillCurrent: @Sendable () async -> Bool
    ) async -> Result<RestoreReport, RestoreFailure> {
        do throws(WindowReadError) {
            let spaceSnapshot = spaces?.snapshot()
            var session = try restorer.openSession()
            var plan = makePlan(layout, session, spaceSnapshot)
            var launch = LaunchReport.none
            let apps = launchApps
                ? LaunchPlanner.apps(toLaunch: plan.appNotRunning, excluding: filter.excludedBundleIDs)
                : []
            if !apps.isEmpty {
                guard await stillCurrent() else { return .failure(.abandoned) }
                launch = await launcher.launch(apps)
                // Launching can take seconds; don't even re-read if the displays changed meanwhile.
                guard await stillCurrent() else { return .failure(.abandoned) }
                if !launch.launched.isEmpty {
                    session = try restorer.openSession()
                    plan = makePlan(layout, session, spaceSnapshot)
                }
            }
            guard await stillCurrent() else { return .failure(.abandoned) }
            let outcomes = await Self.applyWithSecondPass(plan.moves, session: session, delay: secondPassDelay)
            return .success(RestoreReport(plan: plan, outcomes: outcomes, launch: launch))
        } catch {
            return .failure(.read(error))
        }
    }

    private func makePlan(
        _ layout: Layout,
        _ session: any WindowRestoreSession,
        _ spaces: SpaceSnapshot?
    ) -> RestorePlan {
        RestorePlanner.plan(
            layout: layout,
            live: session.windows,
            runningBundleIDs: session.runningBundleIDs,
            displays: displays,
            filter: filter,
            spaces: spaces
        )
    }

    /// Applies the moves, waits, then retries only those that didn't land (apps that animate or snap back).
    private static func applyWithSecondPass(
        _ moves: [WindowMove],
        session: any WindowRestoreSession,
        delay: Duration
    ) async -> [MoveOutcome] {
        let first = session.apply(moves)
        let retryIndices = first.indices.filter { first[$0] != .moved }
        guard !retryIndices.isEmpty else { return first }
        // Task.sleep only throws CancellationError; a cancelled restore still finishes its second pass.
        try? await Task.sleep(for: delay)
        let retried = Dictionary(uniqueKeysWithValues: zip(retryIndices, session.apply(retryIndices.map { moves[$0] })))
        return first.indices.map { retried[$0] ?? first[$0] }
    }
}
