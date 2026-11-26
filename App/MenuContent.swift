import AppKit
import SwiftUI
import VibeCore

struct MenuContent: View {
    let status: MenuBarStatus

    var body: some View {
        Text(status.title)
            .disabled(true)
        Divider()
        Text("\(VibeCore.appName) \(VibeCore.version)")
            .disabled(true)
        Divider()
        Button("Quit \(VibeCore.appName)") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
