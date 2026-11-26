import SwiftUI
import VibeCore

/// The "Locations" submenu: every saved location, with Rename and Delete.
struct LocationsMenu: View {
    let coordinator: AppCoordinator

    var body: some View {
        let locations = coordinator.sortedLocations
        if !locations.isEmpty {
            Menu("Locations") {
                ForEach(locations) { location in
                    Menu(title(for: location)) {
                        Text(detail(for: location))
                            .disabled(true)
                        Divider()
                        Button("Rename…") { rename(location) }
                        Button("Delete…") { delete(location) }
                    }
                }
            }
        }
    }

    private func isCurrent(_ location: Location) -> Bool {
        location.id == coordinator.currentLocationID
    }

    private func title(for location: Location) -> String {
        isCurrent(location) ? "✓ \(location.name)" : location.name
    }

    private func detail(for location: Location) -> String {
        let displays = location.fingerprint.displayCount
        let screens = "\(displays) \(displays == 1 ? "display" : "displays")"
        guard let layout = location.preferredLayout else { return "\(screens) · no layout saved" }
        return "\(screens) · \(layout.windows.count) windows · saved \(Self.when(layout.capturedAt))"
    }

    private func rename(_ location: Location) {
        LocationNamePrompt.rename(from: location.name) { try coordinator.renameLocation(location.id, to: $0) }
    }

    private func delete(_ location: Location) {
        LocationNamePrompt.confirmDelete(location.name, isCurrent: isCurrent(location)) {
            try coordinator.deleteLocation(location.id)
        }
    }

    /// "10:02" today, otherwise "26 Nov, 10:02".
    static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}
