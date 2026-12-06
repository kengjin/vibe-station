import Foundation
import os
import VibeCore

/// Runs window actions on the focused window, one at a time.
///
/// Reads the screens on the main actor, then reads, plans and moves the window off it
/// (Accessibility calls block), and keeps what the action left behind for Restore and cycling.
@MainActor
final class WindowActionRunner {
    private static let log = AppLog(category: "WindowActions")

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
    /// Windows forgotten while an action ran, so its result doesn't bring them back.
    private var forgottenWhileRunning: Set<UInt32> = []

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
        guard pending == nil else {
            Self.log.notice("Shortcut \(action.rawValue) dropped: another window action is running")
            return
        }
        coordinator.refreshAccessibility()
        guard coordinator.isAccessibilityGranted else {
            Self.log.notice("Shortcut \(action.rawValue) needs Accessibility access")
            coordinator.requestAccessibility()
            return
        }
        guard coordinator.canRunWindowActions else {
            coordinator.reconcileSessionLock()
            Self.log.notice("Shortcut \(action.rawValue) dropped: \(coordinator.windowActionBlocker)")
            return
        }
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

    /// Moves a dragged window to a snap area's target and remembers it like a shortcut would.
    /// `before` is the frame to go back to on Restore or unsnap.
    func snap(_ handle: any FocusedWindowHandle, action: WindowAction, target: Rect, before: Rect) {
        guard pending == nil, coordinator.canRunWindowActions else {
            Self.log.notice("Snap dropped: another window action or a restore is running")
            return
        }
        let request = SnapRequest(
            action: action, target: target, before: before, screens: screens.screenAreas(), state: state
        )
        pending = Task { [weak self] in
            let result = await Task.detached { Self.executeSnap(request, on: handle) }.value
            self?.finish(result)
        }
    }

    /// Forgets a window's snap, e.g. once it has been dragged away and given its old size back.
    func forget(windowID: UInt32) {
        state = WindowActionState(history: state.history.removing(windowID: windowID), cycle: .initial)
        if pending != nil {
            forgottenWhileRunning.insert(windowID)
        }
    }

    private func finish(_ result: Result) {
        pending = nil
        lastOutcome = result.outcome
        if let newState = result.state {
            let history = forgottenWhileRunning.reduce(newState.history) { $0.removing(windowID: $1) }
            state = WindowActionState(history: history, cycle: newState.cycle)
        }
        forgottenWhileRunning = []
        Self.log.info("Window action finished: \(String(describing: result.outcome))")
        switch result.outcome {
        case let .failed(reason):
            Self.log.notice("Window action failed: \(reason)")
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

    struct SnapRequest: Sendable {
        let action: WindowAction
        let target: Rect
        let before: Rect
        let screens: [ScreenArea]
        let state: WindowActionState
    }

    nonisolated static func executeSnap(_ request: SnapRequest, on handle: any FocusedWindowHandle) -> Result {
        guard let final = apply(request.target, to: handle, screens: request.screens) else {
            return Result(outcome: .failed("The window didn't move"), state: nil)
        }
        let dragged = handle.window
        let before = FocusedWindow(
            id: dragged.id, bundleID: dragged.bundleID, frame: request.before,
            isResizable: dragged.isResizable, isFullScreen: dragged.isFullScreen
        )
        let state = request.state.after(request.action, window: before, fraction: .half, final: final)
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
