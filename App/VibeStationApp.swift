import SwiftUI
import VibeCore

@main
@MainActor
struct VibeStationApp: App {
    var body: some Scene {
        MenuBarExtra {
            MenuContent(status: .initial)
        } label: {
            Label(MenuBarStatus.initial.title, systemImage: "rectangle.3.group")
                .labelStyle(.titleAndIcon)
        }
        .menuBarExtraStyle(.menu)
    }
}
