import AppKit
import ApplicationServices
import os

/// Calls `onChange` whenever any app's windows move, resize, open, close,
/// minimise or un-minimise, and when apps launch or quit.
///
/// Event-driven: one `AXObserver` per app on the main run loop, plus
/// `NSWorkspace` launch/quit notifications. Nothing is polled. `onChange`
/// carries no detail; the coordinator debounces it and re-reads all windows.
@MainActor
final class WindowChangeObserver {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "WindowChangeObserver")
    private static let messagingTimeout: Float = 0.3
    private static let appNotifications = [kAXWindowCreatedNotification]
    private static let windowNotifications = [
        kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification, kAXUIElementDestroyedNotification,
    ]

    private let onChange: @MainActor () -> Void
    private var observers: [pid_t: AXObserver] = [:]
    private var tokens: [any NSObjectProtocol] = []

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    /// Starts listening for app launches and quits and attaches to every running app. Safe to call twice.
    func start() {
        guard tokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let launched = NSWorkspace.didLaunchApplicationNotification
        let terminated = NSWorkspace.didTerminateApplicationNotification
        tokens = [
            center.addObserver(forName: launched, object: nil, queue: .main) { [weak self] note in
                let pid = Self.pid(in: note)
                MainActor.assumeIsolated { self?.appLaunched(pid) }
            },
            center.addObserver(forName: terminated, object: nil, queue: .main) { [weak self] note in
                let pid = Self.pid(in: note)
                MainActor.assumeIsolated { self?.appTerminated(pid) }
            },
        ]
        attachToRunningApps()
    }

    /// Stops all observation. Safe to call twice; also runs when the observer is released.
    func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        for observer in observers.values {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observers = [:]
    }

    isolated deinit {
        stop()
    }

    /// Attaches to apps not yet observed. Called at start and again when Accessibility is granted.
    func attachToRunningApps() {
        guard AXIsProcessTrusted() else { return }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let windowOwners = WindowOwningApps.current(excluding: ownPID).map(\.pid)
        let regularApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .map(\.processIdentifier)
        for pid in Set(windowOwners + regularApps) where pid > 0 && pid != ownPID {
            attach(to: pid)
        }
    }

    private nonisolated static func pid(in note: Notification) -> pid_t? {
        (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
    }

    private func appLaunched(_ pid: pid_t?) {
        if let pid, pid > 0, pid != ProcessInfo.processInfo.processIdentifier {
            attach(to: pid)
        }
        onChange()
    }

    private func appTerminated(_ pid: pid_t?) {
        if let pid, let observer = observers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        onChange()
    }

    private func attach(to pid: pid_t) {
        guard observers[pid] == nil else { return }
        var created: AXObserver?
        let code = AXObserverCreate(pid, Self.callback, &created)
        guard code == .success, let observer = created else {
            Self.log.debug("Can't observe pid \(pid): AX error \(code.rawValue)")
            return
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
        let added = Self.appNotifications.filter { add($0, on: app, observer: observer) }
        guard !added.isEmpty else {
            Self.log.debug("Pid \(pid) accepts no window notifications")
            return
        }
        for window in (try? app.elements(kAXWindowsAttribute)) ?? [] {
            observeWindow(window, observer: observer)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func observeWindow(_ window: AXUIElement, observer: AXObserver) {
        for name in Self.windowNotifications {
            add(name, on: window, observer: observer)
        }
    }

    @discardableResult
    private func add(_ name: String, on element: AXUIElement, observer: AXObserver) -> Bool {
        let code = AXObserverAddNotification(
            observer, element, name as CFString, Unmanaged.passUnretained(self).toOpaque()
        )
        return code == .success || code == .notificationAlreadyRegistered
    }

    private func handle(_ name: String, element: AXUIElement, observer: AXObserver) {
        if name == kAXWindowCreatedNotification {
            observeWindow(element, observer: observer)
        }
        onChange()
    }

    /// AX callbacks arrive on the run loop the source was added to: the main one.
    private static let callback: AXObserverCallback = { observer, element, name, refcon in
        guard let refcon else { return }
        let target = Unmanaged<WindowChangeObserver>.fromOpaque(refcon).takeUnretainedValue()
        let notification = name as String
        // CF objects aren't Sendable, but this callback already runs on the main thread
        // and the values never leave it.
        nonisolated(unsafe) let element = element
        nonisolated(unsafe) let observer = observer
        MainActor.assumeIsolated { target.handle(notification, element: element, observer: observer) }
    }
}
