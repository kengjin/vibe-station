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
