import SwiftUI
import VibeCore

/// The Settings window (⌘, from the menu). More settings arrive in Phase 6.
struct SettingsView: View {
    let coordinator: AppCoordinator

    var body: some View {
        Form {
            Section {
                Toggle("Save layout automatically", isOn: autoSaveBinding)
                Text(
                    "Saves each location's layout a couple of seconds after you move, resize, open or close a window. "
                        + "Save Layout Now and restoring on reconnect work either way."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Layouts")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var autoSaveBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isAutoSaveEnabled },
            set: { coordinator.setAutoSaveEnabled($0) }
        )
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
