import Foundation

/// Calls `onChange` shortly after any app's Accessibility trust changes.
/// Uses the system's distributed notification, so no polling is needed.
@MainActor
final class AccessibilityChangeObserver {
    private static let notificationName = Notification.Name("com.apple.accessibility.api")
    /// The new trust value can lag the notification slightly.
    private static let settleDelay = Duration.milliseconds(500)

    private let onChange: @MainActor () -> Void
    private var token: (any NSObjectProtocol)?
    private var pending: Task<Void, Never>?

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    /// Starts listening. Safe to call twice.
    func start() {
        guard token == nil else { return }
        token = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
    }

    /// Stops listening. Safe to call twice.
    func stop() {
        if let token {
            DistributedNotificationCenter.default().removeObserver(token)
        }
        token = nil
        pending?.cancel()
        pending = nil
    }

    isolated deinit {
        stop()
    }

    private func schedule() {
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            // Task.sleep only throws CancellationError: a newer notification replaced this one.
            try? await Task.sleep(for: Self.settleDelay)
            guard !Task.isCancelled else { return }
            self?.onChange()
        }
    }
}
