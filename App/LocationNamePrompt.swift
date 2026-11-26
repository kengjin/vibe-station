import AppKit

/// Modal prompts for naming, renaming and deleting locations.
@MainActor
enum LocationNamePrompt {
    /// Asks for a name for the current, unrecognised set of displays.
    static func run(save: (String) throws -> Void) {
        ask(
            title: "Name this location",
            message: "Vibe Station will remember this set of displays under this name.",
            initial: "",
            button: "Save",
            save: save
        )
    }

    static func rename(from current: String, save: (String) throws -> Void) {
        ask(
            title: "Rename “\(current)”",
            message: "The new name shows in the menu bar while you're at this location.",
            initial: current,
            button: "Rename",
            save: save
        )
    }

    /// Asks before forgetting a location. Calls `delete` only if confirmed.
    static func confirmDelete(_ name: String, isCurrent: Bool, delete: () throws -> Void) {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete “\(name)”?"
        alert.informativeText = "Its saved layouts are forgotten. This can't be undone."
            + (isCurrent ? " You're at this location now, so it becomes a new, unnamed location." : "")
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        perform(delete, failure: "Couldn't delete the location")
    }

    private static func ask(
        title: String,
        message: String,
        initial: String,
        button: String,
        save: (String) throws -> Void
    ) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "e.g. Office"
        field.stringValue = initial
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        perform({ try save(field.stringValue) }, failure: "Couldn't save the location")
    }

    private static func perform(_ action: () throws -> Void, failure: String) {
        do {
            try action()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = failure
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
