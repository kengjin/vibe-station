import AppKit
import os
import VibeCore

/// Snap areas: turns mouse drags in other apps into window snaps.
///
/// On the first drag event it finds the window under the cursor (off the main actor), then reads
/// that window's frame until `DragSnapSession` knows whether it's being moved, at most
/// `maxFrameReads` times. After that it works from the cursor alone, so a drag costs a few
/// Accessibility reads, not one per mouse event.
@MainActor
final class DragSnapController {
    private nonisolated static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "SnapAreas")
    private static let maxFrameReads = 20

    private enum Phase {
        case idle
        /// Button down; the window isn't looked up until the mouse moves.
        case armed(Point)
        case locating
        case tracking(any FocusedWindowHandle)
        /// Not a drag we snap: no window, an excluded app, or snapping not possible now.
        case off
    }

    private let coordinator: AppCoordinator
    private let runner: WindowActionRunner
    private let model: SnapAreasModel
    private let locator: any WindowLocating
    private let screens: any ScreenAreaProviding
    private let overlay: any FootprintPresenting
    private let haptics: @MainActor () -> Void
    private let watchesMouse: Bool
    private var monitor: MouseDragMonitor?
    private var phase = Phase.idle
    private var session = DragSnapSession.idle
    /// Bumped on every mouse-down, so results from an earlier drag are dropped.
    private var generation = 0
    private var latestCursor: Point?
    private var frameReads = 0
    private var isReadingFrame = false
    /// A window lookup still running, from this drag or an earlier one. A hung app can hold a
    /// lookup for seconds, so a new drag doesn't start another until it returns.
    private var isLocating = false
    /// The unsnap restore of this drag, which a snap on release must wait for.
    private var restoreTask: Task<Void, Never>?
    /// The last background step started. Exposed for tests.
    private(set) var pendingWork: Task<Void, Never>?

    init(
        coordinator: AppCoordinator,
        runner: WindowActionRunner,
        model: SnapAreasModel,
        locator: any WindowLocating = AXWindowLocator(),
        screens: any ScreenAreaProviding = NSScreenAreaProvider(),
        overlay: any FootprintPresenting = FootprintOverlay(),
        haptics: @escaping @MainActor () -> Void = DragSnapController.alignmentHaptic,
        watchesMouse: Bool = true
    ) {
        self.coordinator = coordinator
        self.runner = runner
        self.model = model
        self.locator = locator
        self.screens = screens
        self.overlay = overlay
        self.haptics = haptics
        self.watchesMouse = watchesMouse
    }

    static func alignmentHaptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Starts or stops watching the mouse to match the settings.
    func refresh() {
        guard model.config.isEnabled else {
            monitor?.stop()
            monitor = nil
            phase = .idle
            overlay.hide()
            return
        }
        guard watchesMouse, monitor == nil else { return }
        let monitor = MouseDragMonitor { [weak self] event in self?.handle(event) }
        monitor.start()
        self.monitor = monitor
    }

    func handle(_ event: MouseDragMonitor.Event) {
        switch event {
        case let .pressed(point): begin(at: point)
        case let .dragged(point): dragged(to: point)
        case let .released(point): ended(at: point)
        }
    }

    private func begin(at point: Point) {
        generation += 1
        overlay.hide()
        session = .idle
        frameReads = 0
        isReadingFrame = false
        restoreTask = nil
        latestCursor = point
        phase = .armed(point)
    }

    private func dragged(to point: Point) {
        latestCursor = point
        switch phase {
        case let .armed(down): locate(at: down)
        case let .tracking(handle): advance(handle, cursor: point)
        case .idle, .locating, .off: break
        }
    }

    private func ended(at point: Point) {
        latestCursor = point
        if case let .tracking(handle) = phase {
            apply(session.ended(), to: handle)
        } else {
            overlay.hide()
        }
        phase = .idle
    }

    private func locate(at down: Point) {
        guard model.config.isEnabled, coordinator.canRunWindowActions, !isLocating else {
            phase = .off
            return
        }
        phase = .locating
        isLocating = true
        let generation = generation
        let locator = locator
        pendingWork = Task { [weak self] in
            let handle = await Task.detached { () -> (any FocusedWindowHandle)? in
                do {
                    return try locator.window(at: down)
                } catch {
                    Self.log.notice("Snap areas couldn't read the window: \(String(describing: error))")
                    return nil
                }
            }.value
            self?.located(handle, down: down, generation: generation)
        }
    }

    private func located(_ handle: (any FocusedWindowHandle)?, down: Point, generation: Int) {
        isLocating = false
        guard generation == self.generation, case .locating = phase else { return }
        guard let handle, isEligible(handle.window) else {
            phase = .off
            return
        }
        let history = runner.state.history
        let start = DragStart(
            window: handle.window,
            cursor: down,
            snappedFrame: handle.window.id.flatMap(history.snapped(for:)),
            originalFrame: handle.window.id.flatMap(history.original(for:))
        )
        session = session.began(start, context: DragSnapContext(screens: screens.screenAreas(), config: model.config))
        phase = .tracking(handle)
        if let latestCursor {
            advance(handle, cursor: latestCursor)
        }
    }

    private func isEligible(_ window: FocusedWindow) -> Bool {
        !window.isFullScreen && !coordinator.layoutFilter.excludedBundleIDs.contains(window.bundleID)
    }

    private func advance(_ handle: any FocusedWindowHandle, cursor: Point) {
        if session.needsWindowFrame {
            readFrame(of: handle)
        } else {
            apply(session.dragged(to: cursor, windowFrame: nil), to: handle)
        }
    }

    private func readFrame(of handle: any FocusedWindowHandle) {
        guard !isReadingFrame else { return }
        guard frameReads < Self.maxFrameReads else {
            phase = .off
            return
        }
        frameReads += 1
        isReadingFrame = true
        let generation = generation
        pendingWork = Task { [weak self] in
            let frame = await Task.detached { handle.currentFrame() }.value
            self?.frameRead(frame, of: handle, generation: generation)
        }
    }

    private func frameRead(_ frame: Rect?, of handle: any FocusedWindowHandle, generation: Int) {
        guard generation == self.generation, case .tracking = phase else { return }
        isReadingFrame = false
        guard let cursor = latestCursor else { return }
        apply(session.dragged(to: cursor, windowFrame: frame), to: handle)
    }

    private func apply(_ step: (DragSnapSession, [DragSnapEffect]), to handle: any FocusedWindowHandle) {
        session = step.0
        for effect in step.1 {
            perform(effect, on: handle)
        }
    }

    private func perform(_ effect: DragSnapEffect, on handle: any FocusedWindowHandle) {
        switch effect {
        case let .restoreSize(frame):
            if let id = handle.window.id {
                runner.forget(windowID: id)
            }
            let restore = Task.detached { _ = handle.setFrame(frame) }
            restoreTask = restore
            pendingWork = restore
        case let .showFootprint(frame):
            overlay.show(frame, animated: model.config.animatesFootprint)
            if model.config.hapticFeedback {
                haptics()
            }
        case .hideFootprint:
            overlay.hide()
        case let .snap(action, target, before):
            // A quick flick can release before the unsnap restore is done; let it finish first.
            guard let restore = restoreTask else {
                runner.snap(handle, action: action, target: target, before: before)
                return
            }
            let runner = runner
            pendingWork = Task {
                await restore.value
                runner.snap(handle, action: action, target: target, before: before)
            }
        }
    }
}
