import AppKit
import CoreGraphics
import os
import VibeCore

/// Reads the connected displays from CoreGraphics.
///
/// Uses the *online* list (not "active"), so a monitor that is asleep still
/// counts as connected and display sleep never looks like an unplug.
///
/// `NSScreen` is main-thread only, so the lookup hops to the main thread when
/// called from elsewhere. The coordinator calls it on the main actor.
struct CGDisplayProvider: DisplayProviding {
    private static let maxDisplays: UInt32 = 32
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "CGDisplayProvider")

    func currentDisplays() -> [DisplayInfo] {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { Self.readDisplays() }
        }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { Self.readDisplays() } }
    }

    @MainActor
    private static func readDisplays() -> [DisplayInfo] {
        let names = screenNames()
        return onlineDisplayIDs().compactMap { id in
            guard !isMirroredSecondary(id), let uuid = uuidString(for: id) else { return nil }
            let bounds = CGDisplayBounds(id)
            return DisplayInfo(
                vendorID: CGDisplayVendorNumber(id),
                modelID: CGDisplayModelNumber(id),
                serialNumber: CGDisplaySerialNumber(id),
                uuid: uuid,
                isBuiltin: CGDisplayIsBuiltin(id) != 0,
                name: names[id] ?? "Display \(id)",
                frame: DisplayFrame(
                    x: bounds.origin.x,
                    y: bounds.origin.y,
                    width: bounds.size.width,
                    height: bounds.size.height
                )
            )
        }
    }

    private static func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        var error = CGGetOnlineDisplayList(0, nil, &count)
        guard error == .success else {
            log.error("CGGetOnlineDisplayList (count) failed: \(error.rawValue)")
            return []
        }
        let capacity = min(count, maxDisplays)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(capacity))
        error = CGGetOnlineDisplayList(capacity, &ids, &count)
        guard error == .success else {
            log.error("CGGetOnlineDisplayList (list) failed: \(error.rawValue)")
            return []
        }
        return Array(ids.prefix(Int(count)))
    }

    private static func isMirroredSecondary(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsInMirrorSet(id) != 0 && CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
    }

    private static func uuidString(for id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else {
            log.error("No UUID for display \(id)")
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    @MainActor
    private static func screenNames() -> [CGDirectDisplayID: String] {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let id = screen.deviceDescription[key] as? CGDirectDisplayID {
                names[id] = screen.localizedName
            }
        }
        return names
    }
}
