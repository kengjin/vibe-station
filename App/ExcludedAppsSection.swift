import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The list of apps Vibe Station never saves, moves or launches.
struct ExcludedAppsSection: View {
    let coordinator: AppCoordinator

    var body: some View {
        Section("Excluded apps") {
            if coordinator.excludedApps.isEmpty {
                Caption("None. Excluded apps' windows are never saved, moved or launched.")
            }
            ForEach(coordinator.excludedApps, id: \.self) { bundleID in
                HStack {
                    AppLabel(bundleID: bundleID)
                    Spacer()
                    Button {
                        coordinator.setExcludedApps(coordinator.excludedApps.filter { $0 != bundleID })
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Stop excluding this app")
                }
            }
            Button("Add App…") { addApps() }
        }
    }

    private func addApps() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Exclude"
        guard panel.runModal() == .OK else { return }
        let picked = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        coordinator.setExcludedApps(coordinator.excludedApps + picked)
    }
}

/// An app's icon and name, looked up by bundle ID. Falls back to the ID if the app isn't installed.
private struct AppLabel: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 18, height: 18)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID)
                if url != nil {
                    Text(bundleID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
