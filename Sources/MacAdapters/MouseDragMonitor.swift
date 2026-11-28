import AppKit
import VibeCore

/// Watches left-button drags in other apps with a global event monitor.
///
/// Event-driven: dragged events only arrive while the button is held, so nothing runs while
/// the mouse is idle. Global monitors never see events aimed at Vibe Station's own windows.
@MainActor
final class MouseDragMonitor {
    enum Event: Equatable {
        case pressed(Point)
        case dragged(Point)
        case released(Point)
    }

    private let handler: @MainActor (Event) -> Void
    private var monitor: Any?

    init(handler: @escaping @MainActor (Event) -> Void) {
        self.handler = handler
    }

    var isRunning: Bool {
        monitor != nil
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            let type = event.type
            // Global monitor handlers run on the main thread.
            MainActor.assumeIsolated { self?.forward(type) }
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    isolated deinit {
        stop()
    }

    private func forward(_ type: NSEvent.EventType) {
        let cursor = ScreenCoordinates.ax(NSEvent.mouseLocation)
        switch type {
        case .leftMouseDown: handler(.pressed(cursor))
        case .leftMouseDragged: handler(.dragged(cursor))
        case .leftMouseUp: handler(.released(cursor))
        default: break
        }
    }
}
