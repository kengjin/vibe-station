import AppKit
import SwiftUI
import VibeCore

struct MenuContent: View {
    let coordinator: AppCoordinator

    var body: some View {
        Text(coordinator.menuStatus.title)
            .disabled(true)
        displaySection
        if coordinator.menuStatus.needsName {
            Button("Name this location…") {
                LocationNamePrompt.run { try coordinator.nameCurrentLocation($0) }
            }
        }
        if let error = coordinator.lastError {
            Divider()
            Text("⚠︎ \(error)")
                .disabled(true)
        }
        Divider()
        Text("\(VibeCore.appName) \(VibeCore.version)")
            .disabled(true)
        Divider()
        Button("Quit \(VibeCore.appName)") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    @ViewBuilder
    private var displaySection: some View {
        let displays = coordinator.currentDisplays
        if !displays.isEmpty {
            Divider()
            Text("Displays")
                .disabled(true)
            ForEach(displays, id: \.uuid) { display in
                Text(display.isBuiltin ? "\(display.name) (built-in)" : display.name)
                    .disabled(true)
            }
        }
    }
}
