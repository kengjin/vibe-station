import SwiftUI
import VibeCore

@main
@MainActor
struct VibeStationApp: App {
    @State private var coordinator: AppCoordinator
    /// Kept for the app's lifetime: the hot-key handler points at it.
    @State private var hotKeys: GlobalHotKeys
    @State private var loginItem = LoginItemModel(service: SMLoginItemService())

    init() {
        let coordinator = AppCoordinator.live()
        // Start at launch, even if the menu is never opened. `start()` is idempotent.
        coordinator.start()
        let hotKeys = GlobalHotKeys()
        LayoutActions.registerHotKeys(hotKeys, for: coordinator)
        _coordinator = State(initialValue: coordinator)
        _hotKeys = State(initialValue: hotKeys)
    }

    /// Extra space between the menu-bar icon and the location name. The status item
    /// ignores SwiftUI spacing and padding, so the gap is part of the title.
    private static let iconGap = " "

    var body: some Scene {
        MenuBarExtra {
            MenuContent(coordinator: coordinator)
        } label: {
            Label {
                Text(Self.iconGap + coordinator.menuStatus.title)
            } icon: {
                Image("MenuBarIcon")
                    .renderingMode(.template)
            }
            .labelStyle(.titleAndIcon)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(coordinator: coordinator, loginItem: loginItem)
        }
    }
}
