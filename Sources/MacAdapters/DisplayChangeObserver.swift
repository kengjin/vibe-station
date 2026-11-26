import CoreGraphics
import Foundation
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
    }

    /// Unregisters the callback. Safe to call twice.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        CGDisplayRemoveReconfigurationCallback(Self.callback, Unmanaged.passUnretained(self).toOpaque())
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
