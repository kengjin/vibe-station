import Foundation
import Observation
import VibeCore

/// The snap-area settings, as the Settings tab edits them. Saved on every change.
@MainActor
@Observable
final class SnapAreasModel {
    private(set) var config: SnapAreaConfig
    @ObservationIgnored private let preferences: Preferences
    /// Called after every change, e.g. to start or stop watching drags.
    @ObservationIgnored var onChange: (@MainActor (SnapAreaConfig) -> Void)?

    init(preferences: Preferences) {
        self.preferences = preferences
        config = preferences.snapAreaConfig
    }

    func update(_ change: (SnapAreaConfig) -> SnapAreaConfig) {
        let updated = change(config)
        guard updated != config else { return }
        config = updated
        preferences.setSnapAreaConfig(updated)
        onChange?(updated)
    }
}
