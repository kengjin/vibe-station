import AppKit

/// Asks the user for a location name with a modal alert.
@MainActor
enum LocationNamePrompt {
    static func run(save: (String) throws -> Void) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Name this location"
        alert.informativeText = "Vibe Station will remember this set of displays under this name."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "e.g. Office"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try save(field.stringValue)
        } catch {
            showError(error)
        }
    }

    private static func showError(_ error: any Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't save the location"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
