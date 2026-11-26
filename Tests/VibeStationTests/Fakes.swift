import Synchronization
import VibeCore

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

    init(_ snapshots: [WindowSnapshot] = []) {
        outcome = Mutex(.success(snapshots))
    }

    init(error: WindowReadError) {
        outcome = Mutex(.failure(error))
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func snapshot() throws(WindowReadError) -> [WindowSnapshot] {
        calls.withLock { $0 += 1 }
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
    let session: FakeRestoreSession
    private let opens = Mutex(0)

    init(
        windows: [WindowSnapshot] = [],
        runningBundleIDs: Set<String> = [],
        script: [[MoveOutcome]] = [],
        error: WindowReadError? = nil
    ) {
        self.error = error
        session = FakeRestoreSession(windows: windows, runningBundleIDs: runningBundleIDs, script: script)
    }

    var openCount: Int {
        opens.withLock { $0 }
    }

    func openSession() throws(WindowReadError) -> any WindowRestoreSession {
        opens.withLock { $0 += 1 }
        if let error {
            throw error
        }
        return session
    }
}
