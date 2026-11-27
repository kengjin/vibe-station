import Foundation
import VibeCore

enum CoordinatorError: Error, Equatable, LocalizedError {
    case notReadyToName
    case invalidName(LocationError)
    case saveFailed(StoreError)
    case notReadyToSave
    case noSavedLayout
    case accessibilityNeeded
    case windowReadFailed
    case locationChanged
    case duplicateName(String)
    case locationNotFound
    case importFailed
    case importTooLarge
    case exportFailed
    case restoreInProgress
    case storeUnreadable

    var errorDescription: String? {
        switch self {
        case .notReadyToName:
            "There is no new location to name right now."
        case .invalidName(.emptyName):
            "Please enter a name."
        case let .invalidName(.nameTooLong(limit)):
            "The name must be \(limit) characters or fewer."
        case .saveFailed:
            "Couldn't save the location. Check disk space and permissions, then try again."
        case .notReadyToSave:
            "Name this location before saving its layout."
        case .noSavedLayout:
            "There's no saved layout for this location yet. Use Save Layout Now first."
        case .accessibilityNeeded:
            "Vibe Station needs Accessibility access to read window positions."
        case .windowReadFailed:
            "Couldn't read your windows. Try again in a moment."
        case .locationChanged:
            "Displays changed while saving. Try again."
        case let .duplicateName(name):
            "There's already a location called “\(name)”. Choose another name."
        case .locationNotFound:
            "That location no longer exists."
        case .importFailed:
            "That file isn't a Vibe Station export, or it's damaged or from a newer version."
        case .importTooLarge:
            "That file is too large to be a Vibe Station export."
        case .exportFailed:
            "Couldn't export the locations."
        case .storeUnreadable:
            "The saved locations file couldn't be read or moved aside, so nothing is saved to protect it. "
                + "Use Show Saved Layouts in Finder to fix or remove it, then relaunch."
        case .restoreInProgress:
            "A restore is already running. Try again when it finishes."
        }
    }
}
