import Foundation
import Testing
import VibeCore

@Suite("Frame validation")
struct FrameValidationTests {
    typealias Fix = RestoreFixtures

    @Test("normal frames, including ones partly off a screen, are fine")
    func plausible() {
        #expect(Rect(x: 100, y: 100, width: 800, height: 600).isPlausibleFrame)
        #expect(Rect(x: -300, y: -40, width: 800, height: 600).isPlausibleFrame)
    }

    @Test("NaN, infinity, empty or negative sizes, and absurd positions are rejected", arguments: [
        Rect(x: .nan, y: 0, width: 100, height: 100),
        Rect(x: 0, y: 0, width: .infinity, height: 100),
        Rect(x: 0, y: 0, width: 0, height: 100),
        Rect(x: 0, y: 0, width: 100, height: -5),
        Rect(x: -99000, y: 0, width: 100, height: 100),
        Rect(x: 0, y: 0, width: 60000, height: 100),
    ])
    func implausible(rect: Rect) {
        #expect(!rect.isPlausibleFrame)
    }

    @Test("a record with a broken frame or no bundle ID is skipped and reported, the rest restore")
    func plannerSkipsBadRecords() {
        let good = Fix.record(title: "Good", index: 0, display: Fixtures.builtin)
        let badFrame = WindowRecord(
            bundleID: "com.test.editor", appPath: "/Applications/Test.app", appName: "Test", title: "Bad",
            indexInApp: 1, displayKey: Fixtures.builtin.key,
            frameInDisplay: Rect(x: .nan, y: 0, width: -1, height: 100),
            relativeFrame: Rect(x: 0, y: 0, width: 0.1, height: 0.1), isMinimized: false
        )
        let noBundle = WindowRecord(
            bundleID: "", appPath: "/Applications/Test.app", appName: "Test", title: "Nameless",
            indexInApp: 0, displayKey: Fixtures.builtin.key,
            frameInDisplay: Rect(x: 0, y: 0, width: 100, height: 100),
            relativeFrame: Rect(x: 0, y: 0, width: 0.1, height: 0.1), isMinimized: false
        )
        let badRelative = WindowRecord(
            bundleID: "com.test.editor", appPath: "/Applications/Test.app", appName: "Test", title: "Rel",
            indexInApp: 2, displayKey: Fixtures.builtin.key,
            frameInDisplay: Rect(x: 0, y: 0, width: 100, height: 100),
            relativeFrame: Rect(x: 0, y: 0, width: 500, height: 0.1), isMinimized: false
        )
        let plan = RestorePlanner.plan(
            layout: Layout(windows: [good, badFrame, noBundle, badRelative], capturedAt: Fixtures.fixedDate),
            live: [Fix.live(title: "Good"), Fix.live(title: "Bad", index: 1), Fix.live(title: "Rel", index: 2)],
            runningBundleIDs: ["com.test.editor"],
            displays: [Fixtures.builtin, Fixtures.dell],
            filter: LayoutFilter()
        )
        #expect(plan.moves.map(\.liveIndex) == [0])
        #expect(plan.invalid.map(\.title).sorted() == ["Bad", "Nameless", "Rel"])
        #expect(plan.moves.allSatisfy { $0.target.isPlausibleFrame })
    }

    @Test("the summary mentions skipped windows")
    func summary() {
        let plan = RestorePlan(
            moves: [], alreadyInPlace: 0, appNotRunning: [], windowNotFound: [],
            invalid: [Fix.record(title: "A")]
        )
        #expect(RestoreSummary(plan: plan, outcomes: []).text
            == "Restored 0 windows · 1 window skipped (damaged saved position)")
    }

    @Test("windows reporting a broken frame aren't saved")
    func notSaved() {
        let broken = Fix.live(title: "Broken", frame: Rect(x: .nan, y: 0, width: 100, height: 100))
        #expect(LayoutFilter().skipReason(for: broken) == .badFrame)
    }
}
