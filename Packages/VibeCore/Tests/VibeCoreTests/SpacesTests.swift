import Foundation
import Testing
import VibeCore

/// Spaces fixtures: the built-in display and the Dell each have their own desktops.
enum SpaceFixtures {
    static let builtinSpaces = DisplaySpaces(displayUUID: Fixtures.builtin.uuid, spaceIDs: [1, 2], currentSpaceID: 1)
    static let dellSpaces = DisplaySpaces(displayUUID: Fixtures.dell.uuid, spaceIDs: [10, 11, 12], currentSpaceID: 10)

    static func snapshot(
        dellCurrent: UInt64 = 10,
        offSpace: [OffSpaceWindow] = []
    ) -> SpaceSnapshot {
        SpaceSnapshot(
            displays: [
                builtinSpaces,
                DisplaySpaces(displayUUID: Fixtures.dell.uuid, spaceIDs: [10, 11, 12], currentSpaceID: dellCurrent),
            ],
            offSpaceWindows: offSpace
        )
    }

    static func offSpace(
        _ bundleID: String = "com.test.editor",
        id: UInt32,
        frame: Rect = Rect(x: 1540, y: -400, width: 800, height: 600),
        space: UInt64 = 11
    ) -> OffSpaceWindow {
        OffSpaceWindow(
            windowID: id, bundleID: bundleID, appPath: "/Applications/Test.app", appName: "Test",
            frame: frame, spaceID: space
        )
    }
}

@Suite("Space numbering")
struct SpaceNumberingTests {
    @Test("desktops are numbered from 1 within their display, like Mission Control")
    func indexes() {
        let spaces = SpaceFixtures.snapshot()
        #expect(spaces.index(of: 1) == 1)
        #expect(spaces.index(of: 12) == 3)
        #expect(spaces.index(of: 99) == nil)
        #expect(spaces.currentIndex(for: Fixtures.dell) == 1)
        #expect(SpaceFixtures.snapshot(dellCurrent: 11).currentIndex(for: Fixtures.dell) == 2)
    }

    @Test("with 'Displays have separate Spaces' off, every display shares one list")
    func shared() {
        let spaces = SpaceSnapshot(
            displays: [DisplaySpaces(displayUUID: nil, spaceIDs: [5, 6], currentSpaceID: 6)],
            offSpaceWindows: []
        )
        #expect(spaces.currentIndex(for: Fixtures.dell) == 2)
        #expect(spaces.currentIndex(for: Fixtures.builtin) == 2)
    }
}

@Suite("Space-aware layout")
struct SpaceAwareLayoutTests {
    let displays = [Fixtures.builtin, Fixtures.dell]

    private static let dellFrame = Rect(x: 1600, y: -400, width: 800, height: 600)

    private func visible(_ title: String, id: UInt32, frame: Rect = dellFrame) -> WindowSnapshot {
        WindowSnapshot(
            bundleID: "com.test.editor", appPath: "/Applications/Test.app", appName: "Test", title: title,
            indexInApp: 0, frame: frame, subrole: "AXStandardWindow", isMinimized: false, isFullScreen: false,
            windowID: id
        )
    }

    private func build(_ snapshots: [WindowSnapshot], spaces: SpaceSnapshot, previous: Layout? = nil) -> Layout {
        SpaceAwareLayout.build(
            from: snapshots, displays: displays, filter: LayoutFilter(), capturedAt: Fixtures.fixedDate,
            context: SpaceContext(spaces: spaces, previous: previous)
        )
    }

    @Test("visible windows record the desktop their display is showing")
    func visibleGetCurrentSpace() {
        let layout = build([visible("Doc", id: 1)], spaces: SpaceFixtures.snapshot(dellCurrent: 11))
        #expect(layout.windows.map(\.spaceIndex) == [2])
    }

    @Test("windows on other desktops are kept, with their desktop number")
    func offSpaceKept() {
        let spaces = SpaceFixtures.snapshot(offSpace: [SpaceFixtures.offSpace(id: 2, space: 12)])
        let layout = build([visible("Doc", id: 1)], spaces: spaces)
        #expect(layout.windows.count == 2)
        #expect(layout.windows.map(\.spaceIndex) == [1, 3])
        #expect(layout.windows[1].indexInApp == 1)
    }

    @Test("a window Accessibility already reported isn't added twice")
    func noDuplicates() {
        let spaces = SpaceFixtures.snapshot(offSpace: [SpaceFixtures.offSpace(id: 1)])
        #expect(build([visible("Doc", id: 1)], spaces: spaces).windows.count == 1)
    }

    @Test("an off-desktop window borrows the title saved last time for the same frame")
    func borrowsTitle() {
        let frame = Rect(x: 1540, y: -400, width: 800, height: 600)
        let earlier = Layout(
            windows: [RestoreFixtures.record(title: "PLAN.md", frame: Rect(x: 100, y: 100, width: 800, height: 600))],
            capturedAt: Fixtures.fixedDate
        )
        let spaces = SpaceFixtures.snapshot(offSpace: [SpaceFixtures.offSpace(id: 9, frame: frame)])
        let layout = build([], spaces: spaces, previous: earlier)
        #expect(layout.windows.first?.title == "PLAN.md")
    }

    @Test("excluded apps and tiny windows on other desktops are skipped")
    func filtered() {
        let spaces = SpaceFixtures.snapshot(offSpace: [
            SpaceFixtures.offSpace("com.skip", id: 3),
            SpaceFixtures.offSpace(id: 4, frame: Rect(x: 1500, y: 0, width: 20, height: 20)),
        ])
        let layout = SpaceAwareLayout.build(
            from: [], displays: displays, filter: LayoutFilter(excludedBundleIDs: ["com.skip"]),
            capturedAt: Fixtures.fixedDate, context: SpaceContext(spaces: spaces, previous: nil)
        )
        #expect(layout.windows.isEmpty)
    }

    @Test("old files without desktop numbers still decode")
    func oldRecordDecodes() throws {
        let record = RestoreFixtures.record(title: "Doc")
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(WindowRecord.self, from: data)
        #expect(decoded.spaceIndex == nil)
        #expect(String(data: data, encoding: .utf8)?.contains("spaceIndex") == false)
    }
}

@Suite("Space-aware restore")
struct SpaceAwareRestoreTests {
    typealias Fix = RestoreFixtures

    private func plan(_ records: [WindowRecord], live: [WindowSnapshot], spaces: SpaceSnapshot?) -> RestorePlan {
        RestorePlanner.plan(
            layout: Layout(windows: records, capturedAt: Fixtures.fixedDate),
            live: live,
            runningBundleIDs: Set(records.map(\.bundleID)),
            displays: [Fixtures.builtin, Fixtures.dell],
            filter: LayoutFilter(),
            spaces: spaces
        )
    }

    @Test("a window saved on another desktop is held back, not given a visible window")
    func heldBack() {
        let onTwo = Fix.record(title: "Doc").withSpaceIndex(2)
        let result = plan([onTwo], live: [Fix.live(title: "Doc")], spaces: SpaceFixtures.snapshot())
        #expect(result.moves.isEmpty)
        #expect(result.onOtherSpaces == [onTwo])
        #expect(result.windowNotFound.isEmpty)
    }

    @Test("once its desktop is showing, the window is restored")
    func restoredOnItsSpace() {
        let onTwo = Fix.record(title: "Doc").withSpaceIndex(2)
        let result = plan([onTwo], live: [Fix.live(title: "Doc")], spaces: SpaceFixtures.snapshot(dellCurrent: 11))
        #expect(result.moves.count == 1)
        #expect(result.onOtherSpaces.isEmpty)
    }

    @Test("with Spaces off, desktop numbers are ignored")
    func ignoredWhenOff() {
        let onTwo = Fix.record(title: "Doc").withSpaceIndex(2)
        #expect(plan([onTwo], live: [Fix.live(title: "Doc")], spaces: nil).moves.count == 1)
    }

    @Test("the summary says how many windows wait on other desktops")
    func summary() {
        let restorePlan = RestorePlan(
            moves: [], alreadyInPlace: 0, appNotRunning: [], windowNotFound: [],
            onOtherSpaces: [Fix.record(title: "A"), Fix.record(title: "B")]
        )
        #expect(RestoreSummary(plan: restorePlan, outcomes: [.moved]).text
            == "Restored 1 window · 2 windows on other desktops")
    }
}
