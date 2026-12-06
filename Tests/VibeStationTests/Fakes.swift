import Foundation
import Synchronization
import VibeCore
@testable import VibeStation

/// Returns a settable list of displays.
final class FakeDisplayProvider: DisplayProviding {
    private let displays: Mutex<[DisplayInfo]>

    init(_ displays: [DisplayInfo]) {
        self.displays = Mutex(displays)
    }

    func set(_ newDisplays: [DisplayInfo]) {
        displays.withLock { $0 = newDisplays }
    }

    func currentDisplays() -> [DisplayInfo] {
        displays.withLock { $0 }
    }
}

enum TestDisplays {
    static let laptop = DisplayInfo(
        vendorID: 1552, modelID: 1, serialNumber: 0, uuid: "LAPTOP-UUID", isBuiltin: true,
        name: "Built-in Display", frame: Rect(x: 0, y: 0, width: 1512, height: 982)
    )
    static let office = DisplayInfo(
        vendorID: 4268, modelID: 2, serialNumber: 99, uuid: "OFFICE-UUID", isBuiltin: false,
        name: "Office Monitor", frame: Rect(x: 1512, y: 0, width: 2560, height: 1440)
    )
}

/// Returns configured window snapshots, or throws a configured error.
final class FakeWindowProvider: WindowProviding {
    private let outcome: Mutex<Result<[WindowSnapshot], WindowReadError>>
    private let calls = Mutex(0)
    /// Runs inside `snapshot()`, e.g. to change the displays mid-read.
    private let onSnapshot: (@Sendable () -> Void)?

    init(_ snapshots: [WindowSnapshot] = [], onSnapshot: (@Sendable () -> Void)? = nil) {
        outcome = Mutex(.success(snapshots))
        self.onSnapshot = onSnapshot
    }

    init(error: WindowReadError) {
        outcome = Mutex(.failure(error))
        onSnapshot = nil
    }

    func set(_ snapshots: [WindowSnapshot]) {
        outcome.withLock { $0 = .success(snapshots) }
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func snapshot() throws(WindowReadError) -> [WindowSnapshot] {
        calls.withLock { $0 += 1 }
        onSnapshot?()
        return try outcome.withLock { $0 }.get()
    }
}

/// A settable Accessibility permission that counts `request()` calls.
final class FakeAccessibility: AccessibilityPermission {
    private let state: Mutex<(granted: Bool, requests: Int)>

    init(isGranted: Bool = true) {
        state = Mutex((isGranted, 0))
    }

    var isGranted: Bool {
        get { state.withLock { $0.granted } }
        set { state.withLock { $0.granted = newValue } }
    }

    var requestCount: Int {
        state.withLock { $0.requests }
    }

    func request() {
        state.withLock { $0.requests += 1 }
    }
}

enum TestWindows {
    static func window(
        _ title: String,
        bundleID: String = "com.example.app",
        index: Int = 0,
        frame: Rect = Rect(x: 100, y: 100, width: 800, height: 600),
        subrole: String? = "AXStandardWindow"
    ) -> WindowSnapshot {
        WindowSnapshot(
            bundleID: bundleID, appPath: "/Applications/Example.app", appName: "Example", title: title,
            indexInApp: index, frame: frame, subrole: subrole, isMinimized: false, isFullScreen: false
        )
    }
}

/// A restore session over fixed windows. Returns scripted outcomes per `apply` call
/// (the last script repeats), or `.moved` for every move when none are scripted.
final class FakeRestoreSession: WindowRestoreSession {
    let windows: [WindowSnapshot]
    let runningBundleIDs: Set<String>
    private let script: [[MoveOutcome]]
    private let batches = Mutex<[[WindowMove]]>([])

    init(windows: [WindowSnapshot], runningBundleIDs: Set<String>, script: [[MoveOutcome]]) {
        self.windows = windows
        self.runningBundleIDs = runningBundleIDs
        self.script = script
    }

    var appliedBatches: [[WindowMove]] {
        batches.withLock { $0 }
    }

    func apply(_ moves: [WindowMove]) -> [MoveOutcome] {
        let call = batches.withLock { batches -> Int in
            batches.append(moves)
            return batches.count - 1
        }
        guard !script.isEmpty else { return moves.map { _ in .moved } }
        let outcomes = script[min(call, script.count - 1)]
        return moves.indices.map { outcomes.indices.contains($0) ? outcomes[$0] : .moved }
    }
}

/// Opens a `FakeRestoreSession`, or throws a configured error.
final class FakeWindowRestorer: WindowRestoring {
    private let error: WindowReadError?
    /// The first this-many opens fail with this error, like apps refusing calls just after wake.
    private let transientFailure: (count: Int, error: WindowReadError)?
    /// Sessions returned by successive `openSession()` calls; the last one repeats.
    let sessions: [FakeRestoreSession]
    private let opens = Mutex(0)

    init(
        windows: [WindowSnapshot] = [],
        runningBundleIDs: Set<String> = [],
        script: [[MoveOutcome]] = [],
        error: WindowReadError? = nil,
        transientFailure: (count: Int, error: WindowReadError)? = nil
    ) {
        self.error = error
        self.transientFailure = transientFailure
        sessions = [FakeRestoreSession(windows: windows, runningBundleIDs: runningBundleIDs, script: script)]
    }

    init(sessions: [FakeRestoreSession]) {
        error = nil
        transientFailure = nil
        self.sessions = sessions
    }

    var session: FakeRestoreSession {
        sessions[0]
    }

    var openCount: Int {
        opens.withLock { $0 }
    }

    func openSession() throws(WindowReadError) -> any WindowRestoreSession {
        let index = opens.withLock { count -> Int in
            count += 1
            return count - 1
        }
        if let error {
            throw error
        }
        if let transientFailure, index < transientFailure.count {
            throw transientFailure.error
        }
        return sessions[min(index, sessions.count - 1)]
    }
}

/// Records launch requests and reports the configured failures.
final class FakeAppLauncher: AppLaunching {
    private let failing: Set<String>
    private let requests = Mutex<[[AppToLaunch]]>([])
    /// Runs on the main actor during each launch, e.g. to change displays mid-restore.
    private let onLaunch: (@MainActor @Sendable () async -> Void)?

    init(failing: Set<String> = [], onLaunch: (@MainActor @Sendable () async -> Void)? = nil) {
        self.failing = failing
        self.onLaunch = onLaunch
    }

    var launched: [[AppToLaunch]] {
        requests.withLock { $0 }
    }

    func launch(_ apps: [AppToLaunch]) async -> LaunchReport {
        requests.withLock { $0.append(apps) }
        if let onLaunch {
            await onLaunch()
        }
        let ids = apps.map(\.bundleID)
        return LaunchReport(launched: ids.filter { !failing.contains($0) }, failed: ids.filter(failing.contains))
    }
}

/// Preferences kept in memory, so tests never touch the app's real defaults.
final class InMemoryPreferenceStorage: PreferenceStorage {
    private let flags = Mutex<[String: Bool]>([:])
    private let lists = Mutex<[String: [String]]>([:])
    private let dictionaries = Mutex<[String: [String: String]]>([:])

    func bool(forKey key: String) -> Bool? {
        flags.withLock { $0[key] }
    }

    func set(_ value: Bool, forKey key: String) {
        flags.withLock { $0[key] = value }
    }

    func strings(forKey key: String) -> [String]? {
        lists.withLock { $0[key] }
    }

    func set(_ value: [String], forKey key: String) {
        lists.withLock { $0[key] = value }
    }

    func stringDictionary(forKey key: String) -> [String: String]? {
        dictionaries.withLock { $0[key] }
    }

    func set(_ value: [String: String], forKey key: String) {
        dictionaries.withLock { $0[key] = value }
    }
}

/// Returns a settable Spaces snapshot, or nil to act as if the private API were missing.
final class FakeSpacesProvider: SpacesProviding {
    private let state: Mutex<SpaceSnapshot?>
    private let calls = Mutex(0)

    init(_ snapshot: SpaceSnapshot? = nil) {
        state = Mutex(snapshot)
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func set(_ snapshot: SpaceSnapshot?) {
        state.withLock { $0 = snapshot }
    }

    func snapshot() -> SpaceSnapshot? {
        calls.withLock { $0 += 1 }
        return state.withLock { $0 }
    }
}

enum TestSpaces {
    /// The office monitor has desktops 101 and 102; the laptop has 1.
    static func snapshot(officeShowing: UInt64 = 101, offSpace: [OffSpaceWindow] = []) -> SpaceSnapshot {
        SpaceSnapshot(
            displays: [
                DisplaySpaces(displayUUID: TestDisplays.laptop.uuid, spaceIDs: [1], currentSpaceID: 1),
                DisplaySpaces(
                    displayUUID: TestDisplays.office.uuid,
                    spaceIDs: [101, 102],
                    currentSpaceID: officeShowing
                ),
            ],
            offSpaceWindows: offSpace
        )
    }
}

/// Whether the fake screen is locked, as the OS would report it now.
@MainActor
final class FakeScreenLock {
    var isLocked: Bool

    init(isLocked: Bool = false) {
        self.isLocked = isLocked
    }
}
