import Foundation
import KeyboardShortcuts
import Synchronization
import Testing
import VibeCore
@testable import VibeStation

/// A focused window that records the frames it was given and answers from a script.
final class FakeFocusedWindowHandle: FocusedWindowHandle {
    let window: FocusedWindow
    private let script: Mutex<[MoveOutcome]>
    private let applied = Mutex<[Rect]>([])
    /// Frames `currentFrame()` returns in turn; the last one repeats.
    private let liveFrames: Mutex<[Rect]>

    init(_ window: FocusedWindow, script: [MoveOutcome] = [], liveFrames: [Rect] = []) {
        self.window = window
        self.script = Mutex(script)
        self.liveFrames = Mutex(liveFrames.isEmpty ? [window.frame] : liveFrames)
    }

    func currentFrame() -> Rect? {
        liveFrames.withLock { $0.count > 1 ? $0.removeFirst() : $0.first }
    }

    var frames: [Rect] {
        applied.withLock { $0 }
    }

    func setFrame(_ target: Rect) -> MoveOutcome {
        applied.withLock { $0.append(target) }
        return script.withLock { $0.isEmpty ? .moved : $0.removeFirst() }
    }
}

final class FakeFocusedWindowController: FocusedWindowControlling {
    private let result: Mutex<Result<FakeFocusedWindowHandle?, WindowReadError>>

    init(_ handle: FakeFocusedWindowHandle?) {
        result = Mutex(.success(handle))
    }

    init(error: WindowReadError) {
        result = Mutex(.failure(error))
    }

    func set(_ handle: FakeFocusedWindowHandle?) {
        result.withLock { $0 = .success(handle) }
    }

    func focusedWindow() throws(WindowReadError) -> (any FocusedWindowHandle)? {
        try result.withLock { $0 }.get()
    }
}

struct FakeScreenAreas: ScreenAreaProviding {
    var areas = [ScreenArea(
        frame: Rect(x: 0, y: 0, width: 1600, height: 1000),
        visibleFrame: Rect(x: 0, y: 25, width: 1600, height: 900)
    )]

    func screenAreas() -> [ScreenArea] {
        areas
    }
}

@MainActor
@Suite("Window actions")
struct WindowActionRunnerTests {
    private static let floating = Rect(x: 200, y: 200, width: 600, height: 400)
    private static let leftHalf = Rect(x: 0, y: 25, width: 800, height: 900)
    private let displays = [TestDisplays.laptop]

    private func window(
        _ frame: Rect = floating, bundleID: String = "com.test.app", isFullScreen: Bool = false
    ) -> FocusedWindow {
        FocusedWindow(id: 7, bundleID: bundleID, frame: frame, isResizable: true, isFullScreen: isFullScreen)
    }

    private func makeRunner(
        _ controller: FakeFocusedWindowController,
        accessibility: FakeAccessibility = FakeAccessibility()
    ) throws -> (WindowActionRunner, AppCoordinator) {
        let location = try Location.make(name: "Desk", fingerprint: LocationFingerprint(displays: displays))
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: InMemoryLocationRepository(locations: [location]),
            preferences: Preferences(storage: InMemoryPreferenceStorage()),
            accessibility: accessibility,
            startObserving: false
        )
        coordinator.start()
        let runner = WindowActionRunner(coordinator: coordinator, controller: controller, screens: FakeScreenAreas())
        return (runner, coordinator)
    }

    private func perform(_ action: WindowAction, on runner: WindowActionRunner) async {
        runner.perform(action)
        await runner.pending?.value
    }

    @Test("a shortcut moves the focused window")
    func movesWindow() async throws {
        let handle = FakeFocusedWindowHandle(window())
        let (runner, _) = try makeRunner(FakeFocusedWindowController(handle))
        await perform(.leftHalf, on: runner)
        #expect(handle.frames == [Self.leftHalf])
        #expect(runner.lastOutcome == .moved)
        #expect(runner.state.history.original(for: 7) == Self.floating)
    }

    @Test("pressing again cycles, and Restore goes back")
    func cyclesAndRestores() async throws {
        let controller = FakeFocusedWindowController(FakeFocusedWindowHandle(window()))
        let (runner, _) = try makeRunner(controller)
        await perform(.leftHalf, on: runner)
        let snapped = FakeFocusedWindowHandle(window(Self.leftHalf))
        controller.set(snapped)
        await perform(.leftHalf, on: runner)
        #expect(snapped.frames == [Rect(x: 0, y: 25, width: 1067, height: 900)])
        let twoThirds = FakeFocusedWindowHandle(window(Rect(x: 0, y: 25, width: 1067, height: 900)))
        controller.set(twoThirds)
        await perform(.restore, on: runner)
        #expect(twoThirds.frames == [Self.floating])
        #expect(runner.state.history.count == 0)
    }

    @Test("a window the app keeps too wide is slid back to the screen edge")
    func realignsOversizedWindow() async throws {
        let tooWide = Rect(x: 800, y: 25, width: 900, height: 900)
        let handle = FakeFocusedWindowHandle(window(), script: [.mismatch(actual: tooWide), .moved])
        let (runner, _) = try makeRunner(FakeFocusedWindowController(handle))
        await perform(.rightHalf, on: runner)
        #expect(handle.frames.last == Rect(x: 700, y: 25, width: 900, height: 900))
        #expect(runner.state.history.snapped(for: 7) == Rect(x: 700, y: 25, width: 900, height: 900))
    }

    @Test("excluded apps, full-screen windows and no window are left alone")
    func skips() async throws {
        let excluded = FakeFocusedWindowHandle(window(bundleID: "com.skip"))
        let controller = FakeFocusedWindowController(excluded)
        let (runner, coordinator) = try makeRunner(controller)
        coordinator.setExcludedApps(["com.skip"])
        await perform(.maximize, on: runner)
        #expect(excluded.frames.isEmpty)
        #expect(runner.lastOutcome == .skipped)

        let fullScreen = FakeFocusedWindowHandle(window(isFullScreen: true))
        controller.set(fullScreen)
        await perform(.maximize, on: runner)
        #expect(fullScreen.frames.isEmpty)

        controller.set(nil)
        await perform(.maximize, on: runner)
        #expect(runner.lastOutcome == .noFocusedWindow)
    }

    @Test("a failed move changes nothing")
    func failedMove() async throws {
        let handle = FakeFocusedWindowHandle(window(), script: [.failed("gone")])
        let (runner, _) = try makeRunner(FakeFocusedWindowController(handle))
        await perform(.leftHalf, on: runner)
        #expect(runner.state == .initial)
        #expect(runner.lastOutcome == .failed("The window didn't move"))
    }

    @Test("without Accessibility, a shortcut asks for it instead")
    func asksForPermission() throws {
        let accessibility = FakeAccessibility(isGranted: false)
        let handle = FakeFocusedWindowHandle(window())
        let (runner, _) = try makeRunner(FakeFocusedWindowController(handle), accessibility: accessibility)
        runner.perform(.leftHalf)
        #expect(runner.pending == nil)
        #expect(accessibility.requestCount == 1)
        #expect(handle.frames.isEmpty)
    }

    @Test("a stale 'no access' is re-checked before asking for permission")
    func refreshesStaleAccess() async throws {
        let accessibility = FakeAccessibility(isGranted: false)
        let handle = FakeFocusedWindowHandle(window())
        let (runner, coordinator) = try makeRunner(FakeFocusedWindowController(handle), accessibility: accessibility)
        accessibility.isGranted = true
        await perform(.leftHalf, on: runner)
        #expect(coordinator.isAccessibilityGranted)
        #expect(accessibility.requestCount == 0)
        #expect(handle.frames == [Self.leftHalf])
    }

    @Test("nothing runs while displays are reconfiguring")
    func waitsForStableDisplays() throws {
        let handle = FakeFocusedWindowHandle(window())
        let (runner, coordinator) = try makeRunner(FakeFocusedWindowController(handle))
        coordinator.send(.reconfigurationBegan)
        runner.perform(.leftHalf)
        #expect(runner.pending == nil)
        #expect(handle.frames.isEmpty)
    }
}

@MainActor
@Suite("Window shortcuts")
struct WindowShortcutsTests {
    @Test("every action has its own stored name")
    func uniqueNames() {
        let names = WindowAction.allCases.map { WindowShortcuts.name(for: $0).rawValue }
        #expect(Set(names).count == WindowAction.allCases.count)
        #expect(!names.contains(KeyboardShortcuts.Name.saveLayout.rawValue))
    }

    @Test("no two defaults share a key combination")
    func distinctDefaults() {
        let all = Array(WindowShortcuts.defaults.values) + [
            KeyboardShortcuts.Name.saveLayout.initialShortcut,
            KeyboardShortcuts.Name.restoreLayout.initialShortcut,
        ].compactMap(\.self)
        #expect(Set(all).count == all.count)
    }

    @Test("the menu and Settings groups list every action exactly once")
    func groupsCoverEveryAction() {
        let listed = WindowShortcuts.groups.flatMap(\.self)
        #expect(listed.count == WindowAction.allCases.count)
        #expect(Set(listed) == Set(WindowAction.allCases))
    }

    @Test("every action has a menu image")
    func menuImages() {
        #expect(WindowAction.allCases.allSatisfy { ActionGlyph.menuImage(for: $0).isTemplate })
    }

    @Test("center half and almost maximize start unbound")
    func unboundDefaults() {
        #expect(WindowShortcuts.defaults[.centerHalf] == nil)
        #expect(WindowShortcuts.defaults[.almostMaximize] == nil)
        #expect(WindowShortcuts.defaults.count == WindowAction.allCases.count - 2)
    }
}
