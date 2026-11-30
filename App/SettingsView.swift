import SwiftUI
import VibeCore

/// The Settings window (⌘, from the menu): one tab per area.
struct SettingsView: View {
    let coordinator: AppCoordinator
    let loginItem: LoginItemModel
    let updates: UpdatesModel
    let snapAreas: SnapAreasModel

    var body: some View {
        TabView {
            GeneralSettingsView(coordinator: coordinator, loginItem: loginItem, updates: updates)
                .tabItem { Label("General", systemImage: "gearshape") }
            ShortcutsSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "command.square") }
            SnapAreasSettingsView(model: snapAreas)
                .tabItem { Label("Snap Areas", systemImage: "macwindow.and.cursorarrow") }
        }
    }
}

/// The General tab: layouts, desktops, excluded apps and data.
struct GeneralSettingsView: View {
    let coordinator: AppCoordinator
    let loginItem: LoginItemModel
    let updates: UpdatesModel

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled))
                if let message = loginItem.message {
                    Caption(message)
                }
            }
            UpdatesSection(model: updates)
            Section("Layouts") {
                Toggle("Save layout automatically", isOn: autoSaveBinding)
                Caption(
                    "Saves each location's layout a couple of seconds after you move, resize, open or close a window. "
                        + "Save Layout Now and restoring on reconnect work either way."
                )
            }
            Section("Desktops (experimental)") {
                Toggle("Remember which desktop each window is on", isOn: spacesBinding)
                Caption(
                    "Saves windows on other desktops too. A restore puts back the windows on the desktop "
                        + "you're looking at; the rest go back when you switch to their desktop. macOS doesn't "
                        + "let apps move windows between desktops, so a window on the wrong desktop is left there."
                )
            }
            ExcludedAppsSection(coordinator: coordinator)
            Section("Data") {
                HStack {
                    Button("Export Locations…") { DataTransfer.export(coordinator) }
                    Button("Import Locations…") { DataTransfer.importFile(into: coordinator) }
                }
                Caption("Exports every location and its layouts to a JSON file, e.g. to move them to another Mac.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { loginItem.refresh() }
    }

    private var spacesBinding: Binding<Bool> {
        Binding(get: { coordinator.isSpacesEnabled }, set: { coordinator.setSpacesEnabled($0) })
    }

    private var autoSaveBinding: Binding<Bool> {
        Binding(get: { coordinator.isAutoSaveEnabled }, set: { coordinator.setAutoSaveEnabled($0) })
    }
}

/// Small secondary text under a setting.
struct Caption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Opens the Settings window and brings it to the front. A menu-bar app has
/// no Dock icon, so the window would otherwise open behind the active app.
struct SettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Settings…") {
            NSApplication.shared.activate()
            openSettings()
        }
        .keyboardShortcut(",")
    }
}
