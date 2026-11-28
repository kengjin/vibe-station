import KeyboardShortcuts
import SwiftUI
import VibeCore

/// The "Move Window" submenu: every window action, for when a shortcut is unknown or taken.
///
/// The menu-bar menu doesn't activate Vibe Station, so the focused window is still the one
/// in the app you were using when you clicked.
struct WindowActionsMenu: View {
    let coordinator: AppCoordinator
    let runner: WindowActionRunner

    var body: some View {
        Menu("Move Window") {
            ForEach(WindowShortcuts.groups.indices, id: \.self) { index in
                if index > 0 {
                    Divider()
                }
                ForEach(WindowShortcuts.groups[index], id: \.self) { action in
                    item(action)
                }
            }
        }
        // Without Accessibility the items stay enabled: choosing one asks for access.
        .disabled(coordinator.isAccessibilityGranted && !coordinator.canRunWindowActions)
    }

    private func item(_ action: WindowAction) -> some View {
        Button {
            runner.perform(action)
        } label: {
            Label {
                Text(action.title)
            } icon: {
                Image(nsImage: ActionGlyph.menuImage(for: action))
            }
        }
        .globalKeyboardShortcut(WindowShortcuts.name(for: action))
    }
}
