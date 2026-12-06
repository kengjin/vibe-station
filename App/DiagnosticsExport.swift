import AppKit
import UniformTypeIdentifiers
import VibeCore

/// Saves a diagnostics report (state summary plus the recent log) where the user picks,
/// so it can be sent from another Mac when something goes wrong.
@MainActor
enum DiagnosticsExport {
    private static let log = AppLog(category: "Diagnostics")

    static func export(_ coordinator: AppCoordinator) {
        NSApp.activate()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = defaultFileName(at: Date())
        panel.message = "The report lists your displays, saved location names and recent app events. "
            + "It contains no window titles or window contents."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        log.notice("Exporting diagnostics")
        let report = DiagnosticReport.render(
            coordinator.diagnosticSnapshot(), log: AppLog.file.contents(), generatedAt: Date()
        )
        do {
            try Data(report.utf8).write(to: url, options: [.atomic])
        } catch {
            log.error("Diagnostics export failed: \(String(describing: error))")
            ErrorAlert.show("Couldn't save the diagnostics report: \(error.localizedDescription)")
        }
    }

    static func defaultFileName(at date: Date) -> String {
        let stamp = date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        return "\(VibeCore.appName) Diagnostics \(stamp).txt"
    }
}
