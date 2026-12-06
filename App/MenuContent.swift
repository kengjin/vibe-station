import AppKit
import KeyboardShortcuts
import os
import SwiftUI
import VibeCore

struct MenuContent: View {
    let coordinator: AppCoordinator
    let windowActions: WindowActionRunner
    let updates: UpdatesModel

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
        if let id = coordinator.currentLocationID, let name = coordinator.currentLocationName {
            Button("Rename This Location…") {
                LocationNamePrompt.rename(from: name) { try coordinator.renameLocation(id, to: $0) }
            }
        }
        LocationsMenu(coordinator: coordinator)
        WindowActionsMenu(coordinator: coordinator, runner: windowActions)
        if let error = coordinator.lastError {
            Divider()
            Text("⚠︎ \(error)")
                .disabled(true)
        }
        Divider()
        Text("\(VibeCore.appName) \(AppVersion.current)")
            .disabled(true)
        if updates.isAvailable {
            Button(updates.menuTitle) { updates.checkNow() }
                .disabled(!updates.canCheck)
        }
        Divider()
        SettingsButton()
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
        Button("Save Layout Now") { LayoutActions.save(coordinator) }
            .globalKeyboardShortcut(.saveLayout)
            .disabled(!coordinator.canSaveLayout)
        Button("Restore Layout") { LayoutActions.restore(coordinator) }
            .globalKeyboardShortcut(.restoreLayout)
            .disabled(!coordinator.canRestoreLayout)
        if coordinator.currentLocationName == nil {
            Text("Name this location to save its layout")
                .disabled(true)
        }
        if let layout = coordinator.currentPreferredLayout {
            Text(
                "Saved layout: \(layout.windows.count) windows, \(layout.appCount) apps · "
                    + LocationsMenu.when(layout.capturedAt)
            )
            .disabled(true)
        }
        if let summary = coordinator.lastSaveSummary {
            Text(summary)
                .disabled(true)
        }
        if let summary = coordinator.lastRestoreSummary {
            Text(summary)
                .disabled(true)
        }
        Button("Show Saved Layouts in Finder") { Self.revealStore() }
        Button("Export Diagnostics…") { DiagnosticsExport.export(coordinator) }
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
            AppLog(category: "MenuContent")
                .error("Can't locate the layout store: \(String(describing: error))")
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
