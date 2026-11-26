import AppKit
import ApplicationServices
import os
import VibeCore

/// Checks and requests the Accessibility permission via the system APIs.
struct SystemAccessibilityPermission: AccessibilityPermission {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "Accessibility")
    private static let promptKey = "AXTrustedCheckOptionPrompt"
    private static let settingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"

    var isGranted: Bool {
        AXIsProcessTrusted()
    }

    func request() {
        _ = AXIsProcessTrustedWithOptions([Self.promptKey: true] as CFDictionary)
        guard let url = URL(string: Self.settingsURL) else {
            Self.log.error("Accessibility settings URL is invalid")
            return
        }
        NSWorkspace.shared.open(url)
    }
}
