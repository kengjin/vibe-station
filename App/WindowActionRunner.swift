import Foundation
import os
import VibeCore

/// Runs window actions on the focused window, one at a time.
///
/// Reads the screens on the main actor, then reads, plans and moves the window off it
/// (Accessibility calls block), and keeps what the action left behind for Restore and cycling.
@MainActor
final class WindowActionRunner {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "WindowActions")

    /// What happened, for logs and tests.
    enum Outcome: Equatable, Sendable {
        case moved
        case nothingToDo
        case noFocusedWindow
        case skipped
        case failed(String)
    }

    private let controller: any FocusedWindowControlling
    private let screens: any ScreenAreaProviding
    /// Strong: the coordinator lives as long as the app and holds no reference back.
    private let coordinator: AppCoordinator
    private(set) var state = WindowActionState.initial
    private(set) var lastOutcome: Outcome?
    /// The action in flight; presses while it runs are dropped. Exposed for tests.
    private(set) var pending: Task<Void, Never>?

    init(
        coordinator: AppCoordinator,
        controller: any FocusedWindowControlling = AXFocusedWindowController(),
        screens: any ScreenAreaProviding = NSScreenAreaProvider()
    ) {
        self.coordinator = coordinator
        self.controller = controller
        self.screens = screens
    }

    func perform(_ action: WindowAction) {
        guard pending == nil else { return }
        guard coordinator.isAccessibilityGranted else {
            coordinator.requestAccessibility()
            return
        }
        guard coordinator.canRunWindowActions else { return }
        let request = Request(
            action: action,
            screens: screens.screenAreas(),
            state: state,
            excluded: coordinator.layoutFilter.excludedBundleIDs
        )
        let controller = controller
        pending = Task { [weak self] in
            let result = await Task.detached { Self.execute(request, with: controller) }.value
            self?.finish(result)
        }
    }

    private func finish(_ result: Result) {
        pending = nil
        lastOutcome = result.outcome
        if let newState = result.state {
            state = newState
        }
        switch result.outcome {
        case let .failed(reason):
            Self.log.notice("Window action failed: \(reason, privacy: .public)")
            if result.permissionLost {
                coordinator.refreshAccessibility()
            }
        default:
            break
        }
    }
}

extension WindowActionRunner {
    struct Request: Sendable {
        let action: WindowAction
        let screens: [ScreenArea]
        let state: WindowActionState
        let excluded: Set<String>
    }

    struct Result: Sendable {
        let outcome: Outcome
        let state: WindowActionState?
        var permissionLost = false
    }

    nonisolated static func execute(_ request: Request, with controller: any FocusedWindowControlling) -> Result {
        let handle: (any FocusedWindowHandle)?
        do {
            handle = try controller.focusedWindow()
        } catch .accessibilityNotGranted {
            return Result(outcome: .failed("No Accessibility access"), state: nil, permissionLost: true)
        } catch {
            return Result(outcome: .failed(String(describing: error)), state: nil)
        }
        guard let handle else { return Result(outcome: .noFocusedWindow, state: nil) }
        let window = handle.window
        guard !window.isFullScreen, !request.excluded.contains(window.bundleID) else {
            return Result(outcome: .skipped, state: nil)
        }
        guard let plan = WindowActionPlanner.plan(
            request.action, window: window, screens: request.screens, state: request.state
        ) else { return Result(outcome: .nothingToDo, state: nil) }
        guard let final = apply(plan.target, to: handle, screens: request.screens) else {
            return Result(outcome: .failed("The window didn't move"), state: nil)
        }
        let state = request.state.after(request.action, window: window, fraction: plan.fraction, final: final)
        return Result(outcome: .moved, state: state)
    }

    /// Sets the frame; if the app kept the window larger than asked, slides it back against
    /// the target's screen edges. Returns where the window ended up, or nil if it couldn't be moved.
    private nonisolated static func apply(
        _ target: Rect,
        to handle: any FocusedWindowHandle,
        screens: [ScreenArea]
    ) -> Rect? {
        switch handle.setFrame(target) {
        case .moved:
            return target
        case .failed:
            return nil
        case let .mismatch(actual):
            guard let corrected = WindowActionPlanner.realigned(actual: actual, target: target, screens: screens) else {
                return actual
            }
            switch handle.setFrame(corrected) {
            case .moved: return corrected
            case let .mismatch(final): return final
            case .failed: return actual
            }
        }
    }
}
