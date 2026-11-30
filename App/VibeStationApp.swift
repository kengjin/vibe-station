import SwiftUI
import VibeCore

@main
@MainActor
struct VibeStationApp: App {
    @State private var coordinator: AppCoordinator
    /// Kept for the app's lifetime: the shortcut handlers point at it weakly.
    @State private var windowActions: WindowActionRunner
    @State private var snapAreas: SnapAreasModel
    /// Kept for the app's lifetime: it owns the mouse monitor.
    @State private var dragSnap: DragSnapController
    @State private var loginItem = LoginItemModel(service: SMLoginItemService())
    @State private var updates = UpdatesModel(service: SparkleUpdateService(isTestHost: Self.isTestHost))

    init() {
        let coordinator = AppCoordinator.live()
        // Start at launch, even if the menu is never opened. `start()` is idempotent.
        coordinator.start()
        let windowActions = WindowActionRunner(coordinator: coordinator)
        WindowShortcuts.register(runner: windowActions, coordinator: coordinator)
        let snapAreas = SnapAreasModel(preferences: coordinator.preferences)
        let dragSnap = DragSnapController(coordinator: coordinator, runner: windowActions, model: snapAreas)
        snapAreas.onChange = { [weak dragSnap] _ in dragSnap?.refresh() }
        dragSnap.refresh()
        _coordinator = State(initialValue: coordinator)
        _windowActions = State(initialValue: windowActions)
        _snapAreas = State(initialValue: snapAreas)
        _dragSnap = State(initialValue: dragSnap)
    }

    /// True when the app is only hosting unit tests, which must never reach the network.
    private static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Extra space between the menu-bar icon and the location name. The status item
    /// ignores SwiftUI spacing and padding, so the gap is part of the title.
    private static let iconGap = " "

    var body: some Scene {
        MenuBarExtra {
            MenuContent(coordinator: coordinator, windowActions: windowActions, updates: updates)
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
            SettingsView(coordinator: coordinator, loginItem: loginItem, updates: updates, snapAreas: snapAreas)
        }
    }
}
