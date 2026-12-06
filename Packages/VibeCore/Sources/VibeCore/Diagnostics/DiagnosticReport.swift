import Foundation

/// Facts about the machine and the app, gathered by the app for a diagnostics export.
public struct DiagnosticSnapshot: Sendable {
    public let appVersion: String
    public let osVersion: String
    public let hardwareModel: String
    /// What the app last believed about Accessibility, and what the system says now.
    /// A mismatch means the app's view went stale.
    public let isAccessibilityGranted: Bool
    public let isAccessibilityTrusted: Bool
    public let isAutoSaveEnabled: Bool
    public let isSpacesEnabled: Bool
    public let isRestoring: Bool
    public let excludedAppCount: Int
    public let tracker: DisplayTracker
    /// The displays the OS reports right now, which may differ from the tracker's.
    public let liveDisplays: [DisplayInfo]

    public init(
        appVersion: String,
        osVersion: String,
        hardwareModel: String,
        isAccessibilityGranted: Bool,
        isAccessibilityTrusted: Bool,
        isAutoSaveEnabled: Bool,
        isSpacesEnabled: Bool,
        isRestoring: Bool,
        excludedAppCount: Int,
        tracker: DisplayTracker,
        liveDisplays: [DisplayInfo]
    ) {
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.hardwareModel = hardwareModel
        self.isAccessibilityGranted = isAccessibilityGranted
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.isAutoSaveEnabled = isAutoSaveEnabled
        self.isSpacesEnabled = isSpacesEnabled
        self.isRestoring = isRestoring
        self.excludedAppCount = excludedAppCount
        self.tracker = tracker
        self.liveDisplays = liveDisplays
    }
}

/// Renders a plain-text diagnostics report: a summary of the app's state followed by
/// the recent log. Window titles are never included.
public enum DiagnosticReport {
    public static func render(_ snapshot: DiagnosticSnapshot, log: String, generatedAt: Date) -> String {
        let sections = [
            header(snapshot, generatedAt: generatedAt),
            displays("Displays the app is tracking", snapshot.tracker.currentDisplays),
            displays("Displays connected now", snapshot.liveDisplays),
            locations(snapshot.tracker.locations, current: snapshot.tracker.currentLocation?.id),
            "== Log ==\n" + (log.isEmpty ? "(empty)\n" : log),
        ]
        return sections.joined(separator: "\n")
    }

    private static func header(_ snapshot: DiagnosticSnapshot, generatedAt: Date) -> String {
        let lines = [
            "== \(VibeCore.appName) diagnostics ==",
            "Generated: \(generatedAt.formatted(.iso8601))",
            "App version: \(snapshot.appVersion)",
            "macOS: \(snapshot.osVersion)",
            "Mac model: \(snapshot.hardwareModel)",
            "Accessibility (app's view / system): \(yesNo(snapshot.isAccessibilityGranted)) / "
                + yesNo(snapshot.isAccessibilityTrusted),
            "Auto-save: \(onOff(snapshot.isAutoSaveEnabled))",
            "Spaces support: \(onOff(snapshot.isSpacesEnabled))",
            "Restore running: \(yesNo(snapshot.isRestoring))",
            "Excluded apps: \(snapshot.excludedAppCount)",
            "Display state: \(snapshot.tracker.logDescription)",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    private static func displays(_ title: String, _ displays: [DisplayInfo]) -> String {
        let rows = displays.map { display in
            let frame = display.frame
            let kind = display.isBuiltin ? "built-in" : "external"
            return "- \(display.name) (\(kind)) \(Int(frame.width))x\(Int(frame.height)) "
                + "at \(Int(frame.x)),\(Int(frame.y)) key \(display.key)"
        }
        return "== \(title) ==\n" + (rows.isEmpty ? "(none)" : rows.joined(separator: "\n")) + "\n"
    }

    private static func locations(_ locations: [Location], current: UUID?) -> String {
        let rows = locations.map { location in
            let marker = location.id == current ? " (current)" : ""
            return "- \"\(location.name)\"\(marker): \(location.fingerprint.displayCount) display(s); "
                + "auto-saved \(describe(location.layout)); saved now \(describe(location.pinnedLayout))"
        }
        return "== Saved locations ==\n" + (rows.isEmpty ? "(none)" : rows.joined(separator: "\n")) + "\n"
    }

    private static func describe(_ layout: Layout?) -> String {
        guard let layout else { return "none" }
        let time = layout.capturedAt.formatted(.iso8601)
        return "\(layout.windows.count) windows from \(layout.appCount) apps at \(time)"
    }

    private static func yesNo(_ value: Bool) -> String {
        value ? "yes" : "no"
    }

    private static func onOff(_ value: Bool) -> String {
        value ? "on" : "off"
    }
}
