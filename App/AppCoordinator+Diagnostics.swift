import Foundation
import VibeCore

/// The state summary at the top of an exported diagnostics report.
extension AppCoordinator {
    func diagnosticSnapshot() -> DiagnosticSnapshot {
        DiagnosticSnapshot(
            appVersion: AppVersion.current,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            hardwareModel: Self.hardwareModel(),
            isAccessibilityGranted: isAccessibilityGranted,
            isAccessibilityTrusted: isAccessibilityTrustedNow,
            isAutoSaveEnabled: isAutoSaveEnabled,
            isSpacesEnabled: isSpacesEnabled,
            isRestoring: isRestoring,
            excludedAppCount: excludedApps.count,
            tracker: tracker,
            liveDisplays: displayProvider.currentDisplays()
        )
    }

    /// The Mac's model identifier, such as "Mac15,3", or "unknown".
    static func hardwareModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "unknown" }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(bytes: bytes, encoding: .utf8) ?? "unknown"
    }
}
