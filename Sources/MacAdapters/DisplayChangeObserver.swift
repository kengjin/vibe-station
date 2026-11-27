import AppKit
import CoreGraphics
import VibeCore

/// Forwards CoreGraphics display reconfiguration callbacks as `DisplayEvent`s.
@MainActor
final class DisplayChangeObserver {
    private let onEvent: @MainActor (DisplayEvent) -> Void
    private var isRunning = false

    init(onEvent: @escaping @MainActor (DisplayEvent) -> Void) {
        self.onEvent = onEvent
    }

    /// Registers the callback. Safe to call twice. Call `stop()` before releasing.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        CGDisplayRegisterReconfigurationCallback(Self.callback, Unmanaged.passUnretained(self).toOpaque())
        observeSleep()
    }

    private var sleepTokens: [any NSObjectProtocol] = []

    /// Sleep is treated like a display change: auto-save freezes as the Mac or its
    /// screens go to sleep (macOS may shuffle windows on wake before any display
    /// callback arrives), and the usual settle runs after waking.
    private func observeSleep() {
        let center = NSWorkspace.shared.notificationCenter
        let freezes = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification]
        let thaws = [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification]
        let pairs = freezes.map { ($0, DisplayEvent.reconfigurationBegan) }
            + thaws.map { ($0, DisplayEvent.reconfigurationEnded) }
        sleepTokens = pairs.map { name, event in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.deliver(event) }
            }
        }
    }

    /// Unregisters the callback. Safe to call twice.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        CGDisplayRemoveReconfigurationCallback(Self.callback, Unmanaged.passUnretained(self).toOpaque())
        sleepTokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        sleepTokens = []
    }

    private func deliver(_ event: DisplayEvent) {
        onEvent(event)
    }

    private static let callback: CGDisplayReconfigurationCallBack = { _, flags, userInfo in
        guard let userInfo else { return }
        let event: DisplayEvent = flags
            .contains(.beginConfigurationFlag) ? .reconfigurationBegan : .reconfigurationEnded
        let address = UInt(bitPattern: userInfo)
        let forward: @Sendable () -> Void = {
            // Only reached on the main thread; the observer is unregistered
            // in `stop()` before it is released.
            MainActor.assumeIsolated {
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                Unmanaged<DisplayChangeObserver>.fromOpaque(pointer).takeUnretainedValue().deliver(event)
            }
        }
        if Thread.isMainThread {
            forward()
        } else {
            DispatchQueue.main.async(execute: forward)
        }
    }
}
