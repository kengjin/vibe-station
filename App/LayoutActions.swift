import SwiftUI

/// Save and restore as the menu items and the global hot keys run them,
/// so both paths report errors the same way.
@MainActor
enum LayoutActions {
    static func save(_ coordinator: AppCoordinator) {
        run { try await coordinator.saveLayoutNow() }
    }

    static func restore(_ coordinator: AppCoordinator) {
        run { try await coordinator.restoreLayout() }
    }

    /// Hooks up ⌃⌥⌘S and ⌃⌥⌘R. Disabled states are respected, so a hot key
    /// does nothing when the menu item would be greyed out.
    static func registerHotKeys(_ hotKeys: GlobalHotKeys, for coordinator: AppCoordinator) {
        hotKeys.register(.saveLayout) { [weak coordinator] in
            guard let coordinator, coordinator.canSaveLayout else { return }
            save(coordinator)
        }
        hotKeys.register(.restoreLayout) { [weak coordinator] in
            guard let coordinator, coordinator.canRestoreLayout else { return }
            restore(coordinator)
        }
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

extension View {
    /// Shows the global shortcut next to the menu item (and makes it work while the menu is open).
    func globalShortcut(_ key: KeyEquivalent) -> some View {
        keyboardShortcut(key, modifiers: [.control, .option, .command])
    }
}
