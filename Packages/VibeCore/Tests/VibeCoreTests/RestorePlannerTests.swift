import Foundation
import Testing
import VibeCore

@Suite("RestorePlanner")
struct RestorePlannerTests {
    typealias Fix = RestoreFixtures
    let displays = [Fixtures.builtin, Fixtures.dell]
    let filter = LayoutFilter()

    private func plan(_ records: [WindowRecord], live: [WindowSnapshot], running: Set<String>? = nil) -> RestorePlan {
        RestorePlanner.plan(
            layout: Layout(windows: records, capturedAt: Fixtures.fixedDate),
            live: live,
            runningBundleIDs: running ?? Set(live.map(\.bundleID)),
            displays: displays,
            filter: filter
        )
    }

    @Test("a moved window gets a move to its saved global frame")
    func movesWindow() {
        let record = Fix.record(
            title: "Doc",
            display: Fixtures.dell,
            frame: Rect(x: 100, y: 50, width: 800, height: 600)
        )
        let result = plan([record], live: [Fix.live(title: "Doc")])
        // Dell origin is (1440, -500), so in-display (100, 50) is global (1540, -450).
        #expect(result.moves == [WindowMove(liveIndex: 0, target: Rect(x: 1540, y: -450, width: 800, height: 600),
                                            minimize: nil)])
        #expect(result.alreadyInPlace == 0)
    }

    @Test("a window already in place (within a point) needs no move")
    func alreadyInPlace() {
        let record = Fix.record(
            title: "Doc",
            display: Fixtures.builtin,
            frame: Rect(x: 10, y: 20, width: 300, height: 200)
        )
        let live = Fix.live(title: "Doc", frame: Rect(x: 10.5, y: 20, width: 300, height: 199.5))
        let result = plan([record], live: [live])
        #expect(result.moves.isEmpty)
        #expect(result.alreadyInPlace == 1)
    }

    @Test("minimised state is restored in both directions")
    func minimiseState() {
        let savedMinimised = Fix.record(title: "A", display: Fixtures.builtin, minimized: true)
        let savedOpen = Fix.record(title: "B", index: 1, display: Fixtures.builtin)
        let live = [Fix.live(title: "A", index: 0), Fix.live(title: "B", index: 1, minimized: true)]
        let result = plan([savedMinimised, savedOpen], live: live)
        #expect(result.moves.map(\.minimize) == [true, false])
    }

    @Test("a window saved minimised and still minimised is left alone")
    func stillMinimised() {
        let record = Fix.record(title: "A", minimized: true)
        let result = plan([record], live: [Fix.live(title: "A", minimized: true)])
        #expect(result.moves.isEmpty)
        #expect(result.alreadyInPlace == 1)
    }

    @Test("windows of apps that aren't running are reported separately")
    func appNotRunning() {
        let mail = Fix.record("com.apple.mail", title: "Inbox")
        let result = plan([mail], live: [], running: [])
        #expect(result.appNotRunning == [mail])
        #expect(result.windowNotFound.isEmpty)
    }

    @Test("a running app with no matching window is reported as not found")
    func windowNotFound() {
        let mail = Fix.record("com.apple.mail", title: "Inbox")
        let result = plan([mail], live: [], running: ["com.apple.mail"])
        #expect(result.windowNotFound == [mail])
        #expect(result.appNotRunning.isEmpty)
    }

    @Test("dialogs and other non-standard live windows are never moved")
    func skipsNonStandardLiveWindows() {
        let record = Fix.record(title: "Doc")
        let dialog = Fix.live(title: "Doc", subrole: "AXDialog")
        let result = plan([record], live: [dialog])
        #expect(result.moves.isEmpty)
        #expect(result.windowNotFound == [record])
    }

    @Test("move indexes point at the live array, skipping filtered windows")
    func indexesIntoLiveArray() {
        let record = Fix.record(title: "Doc", display: Fixtures.builtin)
        let live = [Fix.live(title: "Panel", subrole: "AXDialog"), Fix.live(title: "Doc")]
        #expect(plan([record], live: live).moves.map(\.liveIndex) == [1])
    }

    @Test("a record for a display that isn't connected uses the first display")
    func missingDisplayFallsBack() {
        let gone = Fixtures.noSerialPanel(uuid: "GONE", x: 9999)
        let record = Fix.record(title: "Doc", display: gone, frame: Rect(x: 0, y: 0, width: 1600, height: 1000))
        let result = plan([record], live: [Fix.live(title: "Doc", frame: Rect(x: 5, y: 5, width: 100, height: 100))])
        // Too big for the built-in screen, so the relative frame is scaled to it.
        #expect(result.moves.first?.target == Rect(x: 0, y: 0, width: 1200, height: 863))
    }
}

@Suite("RestoreSummary")
struct RestoreSummaryTests {
    @Test("summary counts outcomes and apps")
    func counts() {
        let mail = RestoreFixtures.record("com.apple.mail", title: "A")
        let mail2 = RestoreFixtures.record("com.apple.mail", title: "B")
        let plan = RestorePlan(
            moves: [],
            alreadyInPlace: 2,
            appNotRunning: [mail, mail2],
            windowNotFound: [RestoreFixtures.record(title: "C")]
        )
        let summary = RestoreSummary(plan: plan, outcomes: [.moved, .moved, .failed("x"), .mismatch(actual: Rect(
            x: 0, y: 0, width: 1, height: 1
        ))])
        #expect(summary.moved == 2)
        #expect(summary.failed == 2)
        #expect(summary.appsNotRunning == 1)
        #expect(summary
            .text ==
            "Restored 2 windows · 2 already in place · 2 couldn't be moved · 1 app not running · 1 window not found")
    }

    @Test("singular wording")
    func singular() {
        let plan = RestorePlan(moves: [], alreadyInPlace: 0, appNotRunning: [], windowNotFound: [])
        #expect(RestoreSummary(plan: plan, outcomes: [.moved]).text == "Restored 1 window")
    }
}
