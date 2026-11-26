import SwiftUI
import VibeCore

@main
@MainActor
struct VibeStationApp: App {
    @State private var coordinator: AppCoordinator

    init() {
        let coordinator = AppCoordinator.live()
        // Start at launch, even if the menu is never opened. `start()` is idempotent.
        coordinator.start()
        _coordinator = State(initialValue: coordinator)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(coordinator: coordinator)
        } label: {
            Label(coordinator.menuStatus.title, systemImage: "rectangle.3.group")
                .labelStyle(.titleAndIcon)
        }
        .menuBarExtraStyle(.menu)
    }
}
