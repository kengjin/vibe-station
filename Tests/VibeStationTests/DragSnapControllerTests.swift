import Foundation
import Synchronization
import Testing
import VibeCore
@testable import VibeStation

final class FakeWindowLocator: WindowLocating {
    private let handle: Mutex<FakeFocusedWindowHandle?>
    private let calls = Mutex(0)

    init(_ handle: FakeFocusedWindowHandle?) {
        self.handle = Mutex(handle)
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func window(at _: Point) throws(WindowReadError) -> (any FocusedWindowHandle)? {
        calls.withLock { $0 += 1 }
        return handle.withLock { $0 }
    }
}

@MainActor
final class FakeFootprint: FootprintPresenting {
    private(set) var shown: [Rect] = []
    private(set) var hideCount = 0

    func show(_ frame: Rect, animated _: Bool) {
        shown.append(frame)
    }

    func hide() {
        hideCount += 1
    }
}

@MainActor
@Suite("Snap areas")
struct DragSnapControllerTests {
    private static let frame = Rect(x: 200, y: 200, width: 600, height: 400)
    private static let moved = Rect(x: 220, y: 210, width: 600, height: 400)
    private static let visible = Rect(x: 0, y: 25, width: 1600, height: 900)
    private let displays = [TestDisplays.laptop]

    private struct Rig {
        let controller: DragSnapController
        let runner: WindowActionRunner
        let coordinator: AppCoordinator
        let model: SnapAreasModel
        let overlay: FakeFootprint
        let locator: FakeWindowLocator
        let haptics: Counter
    }

    @MainActor
    final class Counter {
        var count = 0
    }

    private func window(_ frame: Rect = frame, bundleID: String = "com.test.app") -> FocusedWindow {
        FocusedWindow(id: 7, bundleID: bundleID, frame: frame, isResizable: true, isFullScreen: false)
    }

    private func makeRig(
        _ handle: FakeFocusedWindowHandle?,
        storage: InMemoryPreferenceStorage = InMemoryPreferenceStorage()
    ) throws -> Rig {
        let location = try Location.make(name: "Desk", fingerprint: LocationFingerprint(displays: displays))
        let preferences = Preferences(storage: storage)
        let coordinator = AppCoordinator(
            displayProvider: FakeDisplayProvider(displays),
            repository: InMemoryLocationRepository(locations: [location]),
            preferences: preferences,
            accessibility: FakeAccessibility(),
            startObserving: false
        )
        coordinator.start()
        let runner = WindowActionRunner(
            coordinator: coordinator, controller: FakeFocusedWindowController(handle), screens: FakeScreenAreas()
        )
        let model = SnapAreasModel(preferences: preferences)
        let overlay = FakeFootprint()
        let locator = FakeWindowLocator(handle)
        let haptics = Counter()
        let controller = DragSnapController(
            coordinator: coordinator, runner: runner, model: model, locator: locator,
            screens: FakeScreenAreas(), overlay: overlay, haptics: { haptics.count += 1 }, watchesMouse: false
        )
        return Rig(
            controller: controller, runner: runner, coordinator: coordinator, model: model,
            overlay: overlay, locator: locator, haptics: haptics
        )
    }

    /// Lets the controller's background steps and any snap finish.
    private func settle(_ rig: Rig) async {
        for _ in 0 ..< 4 {
            await rig.controller.pendingWork?.value
            await rig.runner.pending?.value
        }
    }

    /// Presses on the title bar and moves the window a little, as a real drag would.
    private func startMove(_ rig: Rig) async {
        rig.controller.handle(.pressed(Point(x: 500, y: 210)))
        rig.controller.handle(.dragged(Point(x: 520, y: 220)))
        await settle(rig)
    }

    @Test("dragging a window to the top edge shows the footprint and maximizes it on release")
    func snapsToTop() async throws {
        let handle = FakeFocusedWindowHandle(window(), liveFrames: [Self.moved])
        let rig = try makeRig(handle)
        await startMove(rig)
        rig.controller.handle(.dragged(Point(x: 800, y: 2)))
        #expect(rig.overlay.shown == [Self.visible])
        rig.controller.handle(.released(Point(x: 800, y: 2)))
        await settle(rig)
        #expect(handle.frames == [Self.visible])
        #expect(rig.runner.state.history.original(for: 7) == Self.frame)
        #expect(rig.haptics.count == 0)
    }

    @Test("a click or a drag that doesn't move the window never snaps")
    func clickDoesNothing() async throws {
        let handle = FakeFocusedWindowHandle(window())
        let rig = try makeRig(handle)
        rig.controller.handle(.pressed(Point(x: 500, y: 210)))
        rig.controller.handle(.released(Point(x: 500, y: 210)))
        #expect(rig.locator.callCount == 0)
        await startMove(rig)
        rig.controller.handle(.dragged(Point(x: 800, y: 2)))
        rig.controller.handle(.released(Point(x: 800, y: 2)))
        await settle(rig)
        #expect(handle.frames.isEmpty)
        #expect(rig.overlay.shown.isEmpty)
    }

    @Test("excluded apps and turned-off snapping are left alone")
    func skips() async throws {
        let handle = FakeFocusedWindowHandle(window(bundleID: "com.skip"), liveFrames: [Self.moved])
        let rig = try makeRig(handle)
        rig.coordinator.setExcludedApps(["com.skip"])
        await startMove(rig)
        rig.controller.handle(.dragged(Point(x: 800, y: 2)))
        #expect(rig.overlay.shown.isEmpty)

        rig.coordinator.setExcludedApps([])
        rig.model.update { $0.with(isEnabled: false) }
        rig.controller.refresh()
        await startMove(rig)
        rig.controller.handle(.dragged(Point(x: 800, y: 2)))
        #expect(rig.overlay.shown.isEmpty)
    }

    @Test("dragging a snapped window away gives it its old size back")
    func unsnaps() async throws {
        let leftHalf = Rect(x: 0, y: 25, width: 800, height: 900)
        let start = FakeFocusedWindowHandle(window())
        let rig = try makeRig(start)
        rig.runner.perform(.leftHalf)
        await rig.runner.pending?.value
        #expect(rig.runner.state.history.snapped(for: 7) == leftHalf)

        let snapped = FakeFocusedWindowHandle(
            window(leftHalf), liveFrames: [Rect(x: 20, y: 35, width: 800, height: 900)]
        )
        let rig2 = try makeRigSharing(rig, handle: snapped)
        rig2.controller.handle(.pressed(Point(x: 400, y: 35)))
        rig2.controller.handle(.dragged(Point(x: 420, y: 45)))
        await settle(rig2)
        // Half-way along the 800 pt title bar → half-way along the 600 pt one.
        #expect(snapped.frames == [Rect(x: 120, y: 35, width: 600, height: 400)])
        #expect(rig.runner.state.history.snapped(for: 7) == nil)
    }

    @Test("a quick flick from snapped to another zone restores, then snaps")
    func unsnapThenSnap() async throws {
        let leftHalf = Rect(x: 0, y: 25, width: 800, height: 900)
        let rig = try makeRig(FakeFocusedWindowHandle(window()))
        rig.runner.perform(.leftHalf)
        await rig.runner.pending?.value
        let snapped = FakeFocusedWindowHandle(
            window(leftHalf), liveFrames: [Rect(x: 20, y: 35, width: 800, height: 900)]
        )
        let rig2 = try makeRigSharing(rig, handle: snapped)
        rig2.controller.handle(.pressed(Point(x: 400, y: 35)))
        rig2.controller.handle(.dragged(Point(x: 420, y: 45)))
        rig2.controller.handle(.dragged(Point(x: 800, y: 2)))
        await settle(rig2)
        rig2.controller.handle(.released(Point(x: 800, y: 2)))
        await settle(rig2)
        // The window lookup finished with the cursor already at the top edge, so the restored
        // window sits under it there: 97.5% along the title bar.
        let restored = Rect(x: 215, y: 35, width: 600, height: 400)
        #expect(snapped.frames == [restored, Self.visible])
        #expect(rig.runner.state.history.original(for: 7) == restored)
    }

    @Test("forgetting a window while an action runs isn't undone when it finishes")
    func forgetWhileRunning() async throws {
        let rig = try makeRig(FakeFocusedWindowHandle(window()))
        rig.runner.perform(.leftHalf)
        rig.runner.forget(windowID: 7)
        await rig.runner.pending?.value
        #expect(rig.runner.state.history.original(for: 7) == nil)
    }

    @Test("haptics play when entering a zone, if turned on")
    func haptics() async throws {
        let handle = FakeFocusedWindowHandle(window(), liveFrames: [Self.moved])
        let rig = try makeRig(handle)
        rig.model.update { $0.with(hapticFeedback: true) }
        await startMove(rig)
        rig.controller.handle(.dragged(Point(x: 800, y: 2)))
        rig.controller.handle(.dragged(Point(x: 810, y: 2)))
        #expect(rig.haptics.count == 1)
    }

    @Test("snap settings are saved and read back")
    func settingsPersist() {
        let storage = InMemoryPreferenceStorage()
        let model = SnapAreasModel(preferences: Preferences(storage: storage))
        var changes = 0
        model.onChange = { _ in changes += 1 }
        model.update { $0.setting(.top, to: .action(.almostMaximize)).with(animatesFootprint: true) }
        model.update { $0 }
        #expect(changes == 1)
        let reloaded = Preferences(storage: storage).snapAreaConfig
        #expect(reloaded.action(for: .top) == .action(.almostMaximize))
        #expect(reloaded.animatesFootprint)
        #expect(Preferences(storage: InMemoryPreferenceStorage()).snapAreaConfig == .standard)
    }

    /// A second controller on the same runner, coordinator and model, dragging another window.
    private func makeRigSharing(_ rig: Rig, handle: FakeFocusedWindowHandle) throws -> Rig {
        let locator = FakeWindowLocator(handle)
        let controller = DragSnapController(
            coordinator: rig.coordinator, runner: rig.runner, model: rig.model, locator: locator,
            screens: FakeScreenAreas(), overlay: rig.overlay, haptics: {}, watchesMouse: false
        )
        return Rig(
            controller: controller, runner: rig.runner, coordinator: rig.coordinator, model: rig.model,
            overlay: rig.overlay, locator: locator, haptics: rig.haptics
        )
    }
}
