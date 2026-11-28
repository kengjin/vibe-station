import Foundation
import VibeCore

/// Where preferences are kept. `UserDefaults` in the app; in memory in tests,
/// so tests never touch the real app's settings.
protocol PreferenceStorage: AnyObject, Sendable {
    func bool(forKey key: String) -> Bool?
    func set(_ value: Bool, forKey key: String)
    func strings(forKey key: String) -> [String]?
    func set(_ value: [String], forKey key: String)
    func stringDictionary(forKey key: String) -> [String: String]?
    func set(_ value: [String: String], forKey key: String)
}

/// `UserDefaults` is documented as thread-safe.
final class UserDefaultsPreferenceStorage: PreferenceStorage, @unchecked Sendable {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func bool(forKey key: String) -> Bool? {
        // Only a real Bool counts; anything else (missing, or a hand-edited wrong type) means "use the default".
        defaults.object(forKey: key) as? Bool
    }

    func set(_ value: Bool, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    func strings(forKey key: String) -> [String]? {
        defaults.object(forKey: key) as? [String]
    }

    func set(_ value: [String], forKey key: String) {
        defaults.set(value, forKey: key)
    }

    func stringDictionary(forKey key: String) -> [String: String]? {
        defaults.object(forKey: key) as? [String: String]
    }

    func set(_ value: [String: String], forKey key: String) {
        defaults.set(value, forKey: key)
    }
}

/// The app's user settings, with their defaults.
struct Preferences: Sendable {
    private enum Key {
        static let autoSave = "autoSaveEnabled"
        static let excludedApps = "excludedBundleIDs"
        static let spaces = "spacesEnabled"
        static let snapEnabled = "snapAreasEnabled"
        static let snapRestoresSize = "snapAreasRestoreSize"
        static let snapHaptics = "snapAreasHaptics"
        static let snapAnimates = "snapAreasAnimate"
        static let snapZones = "snapAreaZones"
    }

    static let defaultAutoSave = true

    private let storage: any PreferenceStorage

    init(storage: any PreferenceStorage = UserDefaultsPreferenceStorage()) {
        self.storage = storage
    }

    var isAutoSaveEnabled: Bool {
        storage.bool(forKey: Key.autoSave) ?? Self.defaultAutoSave
    }

    func setAutoSaveEnabled(_ enabled: Bool) {
        storage.set(enabled, forKey: Key.autoSave)
    }

    /// Bundle IDs of apps that are never saved, moved or launched. Cleaned on read,
    /// since the defaults file can be edited by hand.
    var excludedApps: [String] {
        LayoutFilter.normalizedExclusions(storage.strings(forKey: Key.excludedApps) ?? [])
    }

    /// Experimental Spaces support. Off unless the user turns it on.
    var isSpacesEnabled: Bool {
        storage.bool(forKey: Key.spaces) ?? false
    }

    func setSpacesEnabled(_ enabled: Bool) {
        storage.set(enabled, forKey: Key.spaces)
    }

    func setExcludedApps(_ bundleIDs: [String]) {
        storage.set(LayoutFilter.normalizedExclusions(bundleIDs), forKey: Key.excludedApps)
    }

    /// Snap-area settings. Damaged stored values fall back to the defaults (see `SnapAreaConfig`).
    var snapAreaConfig: SnapAreaConfig {
        let standard = SnapAreaConfig.standard
        return SnapAreaConfig(
            storedActions: storage.stringDictionary(forKey: Key.snapZones) ?? [:],
            isEnabled: storage.bool(forKey: Key.snapEnabled) ?? standard.isEnabled,
            restoresSizeOnUnsnap: storage.bool(forKey: Key.snapRestoresSize) ?? standard.restoresSizeOnUnsnap,
            hapticFeedback: storage.bool(forKey: Key.snapHaptics) ?? standard.hapticFeedback,
            animatesFootprint: storage.bool(forKey: Key.snapAnimates) ?? standard.animatesFootprint
        )
    }

    func setSnapAreaConfig(_ config: SnapAreaConfig) {
        storage.set(config.storedActions, forKey: Key.snapZones)
        storage.set(config.isEnabled, forKey: Key.snapEnabled)
        storage.set(config.restoresSizeOnUnsnap, forKey: Key.snapRestoresSize)
        storage.set(config.hapticFeedback, forKey: Key.snapHaptics)
        storage.set(config.animatesFootprint, forKey: Key.snapAnimates)
    }
}
