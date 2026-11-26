import AppKit
import ApplicationServices
import os
import VibeCore

/// Launches apps in the background with `NSWorkspace`, up to four at a time,
/// and waits for each one's first window (or a timeout) so the restore that
/// follows has windows to move.
struct WorkspaceAppLauncher: AppLaunching {
    static let maxConcurrentLaunches = 4
    static let windowTimeout: Duration = .seconds(10)
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AppLauncher")

    func launch(_ apps: [AppToLaunch]) async -> LaunchReport {
        var succeeded = Set<String>()
        await withTaskGroup(of: (String, Bool).self) { group in
            var next = 0
            func addNext() {
                guard next < apps.count else { return }
                let app = apps[next]
                next += 1
                group.addTask { await (app.bundleID, Self.launchOne(app)) }
            }
            for _ in 0 ..< Self.maxConcurrentLaunches {
                addNext()
            }
            for await (bundleID, didLaunch) in group {
                if didLaunch {
                    succeeded.insert(bundleID)
                }
                addNext()
            }
        }
        let ids = apps.map(\.bundleID)
        return LaunchReport(launched: ids.filter(succeeded.contains), failed: ids.filter { !succeeded.contains($0) })
    }

    @MainActor
    private static func launchOne(_ app: AppToLaunch) async -> Bool {
        guard let url = resolve(app) else {
            log.error("Can't find \(app.appName, privacy: .public) (\(app.bundleID, privacy: .public)) to launch")
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        do {
            let running = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            let hasWindow = await WindowAppearanceWaiter(app: running).wait(timeout: windowTimeout)
            log
                .notice(
                    "Launched \(app.appName, privacy: .public)\(hasWindow ? "" : " (no window yet)", privacy: .public)"
                )
            return true
        } catch {
            log
                .error(
                    "Launching \(app.appName, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
                )
            return false
        }
    }

    /// The saved path if it still holds the same app, otherwise wherever Launch Services finds it now
    /// (the app may have moved or been updated). The saved path is only trusted when its bundle ID matches.
    private static func resolve(_ app: AppToLaunch) -> URL? {
        let saved = URL(fileURLWithPath: app.appPath)
        if Bundle(url: saved)?.bundleIdentifier == app.bundleID {
            return saved
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
    }
}

/// Waits until a just-launched app has at least one window, without polling:
/// once the app has finished launching (KVO), an `AXObserver` listens for
/// `kAXWindowCreated`. Gives up after the timeout.
@MainActor
private final class WindowAppearanceWaiter {
    private let app: NSRunningApplication
    private var continuation: CheckedContinuation<Bool, Never>?
    private var observer: AXObserver?
    private var launchObservation: NSKeyValueObservation?
    private var timeout: Task<Void, Never>?

    init(app: NSRunningApplication) {
        self.app = app
    }

    func wait(timeout duration: Duration) async -> Bool {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            timeout = Task { [weak self] in
                try? await Task.sleep(for: duration)
                self?.finish(false)
            }
            launchObservation = app.observe(\.isFinishedLaunching) { [weak self] _, _ in
                Task { @MainActor in self?.watchForWindows() }
            }
            if app.isFinishedLaunching {
                watchForWindows()
            }
        }
    }

    private func watchForWindows() {
        let pid = app.processIdentifier
        guard continuation != nil, observer == nil, app.isFinishedLaunching, pid > 0 else { return }
        let element = AXUIElementCreateApplication(pid)
        if let windows = try? element.elements(kAXWindowsAttribute), !windows.isEmpty {
            finish(true)
            return
        }
        var created: AXObserver?
        guard AXObserverCreate(pid, Self.callback, &created) == .success, let created else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverAddNotification(created, element, kAXWindowCreatedNotification as CFString, refcon)
            == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observer = created
    }

    private func finish(_ result: Bool) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel()
        launchObservation?.invalidate()
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        continuation.resume(returning: result)
    }

    private static let callback: AXObserverCallback = { _, _, _, refcon in
        guard let refcon else { return }
        let waiter = Unmanaged<WindowAppearanceWaiter>.fromOpaque(refcon).takeUnretainedValue()
        MainActor.assumeIsolated { waiter.finish(true) }
    }
}
