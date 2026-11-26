import AppKit

/// Shows a simple modal error alert.
@MainActor
enum ErrorAlert {
    static func show(_ message: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
