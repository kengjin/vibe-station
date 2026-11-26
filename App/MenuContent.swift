import AppKit
import os
import SwiftUI
import VibeCore

struct MenuContent: View {
    let coordinator: AppCoordinator

    var body: some View {
        Text(coordinator.menuStatus.title)
            .disabled(true)
        displaySection
        layoutSection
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
        .onAppear { coordinator.refreshAccessibility() }
    }

    @ViewBuilder
    private var layoutSection: some View {
        Divider()
        if !coordinator.isAccessibilityGranted {
            Button("Grant Accessibility Access…") { coordinator.requestAccessibility() }
            Text("Needed to read and move windows")
                .disabled(true)
        }
        Button("Save Layout Now") { saveLayout() }
            .keyboardShortcut("s")
            .disabled(!coordinator.canSaveLayout)
        if coordinator.currentLocationName == nil {
            Text("Name this location to save its layout")
                .disabled(true)
        }
        if let layout = coordinator.currentPreferredLayout {
            Text("Saved layout: \(layout.windows.count) windows, \(layout.appCount) apps")
                .disabled(true)
        }
        if let summary = coordinator.lastSaveSummary {
            Text(summary)
                .disabled(true)
        }
        Button("Show Saved Layouts in Finder") { Self.revealStore() }
    }

    private func saveLayout() {
        Task {
            do {
                try await coordinator.saveLayoutNow()
            } catch {
                ErrorAlert.show(error.localizedDescription)
            }
        }
    }

    private static func revealStore() {
        do {
            let url = try JSONLocationRepository.defaultFileURL()
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                NSWorkspace.shared.open(url.deletingLastPathComponent())
            }
        } catch {
            Logger(subsystem: "dev.vibestation.VibeStation", category: "MenuContent")
                .error("Can't locate the layout store: \(String(describing: error), privacy: .public)")
        }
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
