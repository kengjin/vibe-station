import Foundation
import Observation

enum LoginItemStatus: Equatable, Sendable {
    case enabled
    case disabled
    /// Registered, but the user must allow it in System Settings ▸ General ▸ Login Items.
    case requiresApproval
    /// macOS can't find the app to register (e.g. running from a disk image).
    case notFound
}

/// Registers Vibe Station to open at login. `SMAppService` in the app; a fake in tests.
@MainActor
protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}

/// The "Open at login" switch. The system is the source of truth, so the
/// state is re-read after every change rather than stored.
@MainActor
@Observable
final class LoginItemModel {
    private(set) var isEnabled = false
    /// Shown under the switch when something needs the user's attention.
    private(set) var message: String?

    @ObservationIgnored private let service: any LoginItemService

    init(service: any LoginItemService) {
        self.service = service
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            refresh()
        } catch {
            refresh()
            message = "Couldn't change the login item: \(error.localizedDescription)"
        }
    }

    func refresh() {
        let status = service.status
        isEnabled = status == .enabled || status == .requiresApproval
        message = switch status {
        case .enabled, .disabled: nil
        case .requiresApproval: "Allow Vibe Station in System Settings ▸ General ▸ Login Items."
        case .notFound: "Move Vibe Station to the Applications folder to open it at login."
        }
    }
}
