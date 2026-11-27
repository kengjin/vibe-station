import AppKit
import os
import UniformTypeIdentifiers
import VibeCore

/// Export and import with the standard save and open panels.
@MainActor
enum DataTransfer {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "DataTransfer")
    private static let defaultFileName = "Vibe Station Locations.json"

    static func export(_ coordinator: AppCoordinator) {
        NSApp.activate()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = defaultFileName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try coordinator.exportLocations()
            try data.write(to: url, options: [.atomic])
        } catch {
            log.error("Export to file failed: \(String(describing: error), privacy: .public)")
            ErrorAlert.show(error.localizedDescription)
        }
    }

    static func importFile(into coordinator: AppCoordinator) {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url, confirmImport() else { return }
        do {
            let result = try coordinator.importLocations(from: readLimited(url))
            showResult(result)
        } catch let error as CoordinatorError {
            ErrorAlert.show(error.localizedDescription)
        } catch {
            log.error("Reading import file failed: \(String(describing: error), privacy: .public)")
            ErrorAlert.show("Couldn't read that file.")
        }
    }

    /// Checks the size before reading, so a huge file is never loaded into memory.
    private static func readLimited(_ url: URL) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= AppCoordinator.maxImportBytes else { throw CoordinatorError.importTooLarge }
        return try Data(contentsOf: url)
    }

    private static func confirmImport() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Import locations?"
        alert.informativeText = "Locations for display sets you already have are replaced, including their layouts. "
            + "Others are added. Your current file is kept as a backup (locations.json.bak)."
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func showResult(_ result: ImportResult) {
        let alert = NSAlert()
        alert.messageText = "Import finished"
        var parts = ["\(result.added) added", "\(result.replaced) replaced"]
        if result.skipped > 0 {
            parts.append("\(result.skipped) skipped (duplicate display sets in the file)")
        }
        alert.informativeText = parts.joined(separator: ", ") + "."
        alert.runModal()
    }
}
