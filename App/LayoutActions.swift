import SwiftUI

/// Save and restore as the menu items and the global shortcuts run them,
/// so both paths report errors the same way.
@MainActor
enum LayoutActions {
    static func save(_ coordinator: AppCoordinator) {
        run { try await coordinator.saveLayoutNow() }
    }

    static func restore(_ coordinator: AppCoordinator) {
        run { try await coordinator.restoreLayout() }
    }

    private static func run(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await operation()
            } catch {
                ErrorAlert.show(error.localizedDescription)
            }
        }
    }
}
