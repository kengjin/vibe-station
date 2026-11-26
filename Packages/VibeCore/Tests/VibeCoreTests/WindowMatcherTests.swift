import Foundation
import Testing
import VibeCore

/// Factories shared by the matcher and planner tests.
enum RestoreFixtures {
    static func record(
        _ bundleID: String = "com.test.editor",
        title: String,
        index: Int = 0,
        display: DisplayInfo = Fixtures.dell,
        frame: Rect = Rect(x: 100, y: 100, width: 800, height: 600),
        minimized: Bool = false
    ) -> WindowRecord {
        let relative = Rect(
            x: frame.x / display.frame.width,
            y: frame.y / display.frame.height,
            width: frame.width / display.frame.width,
            height: frame.height / display.frame.height
        )
        return WindowRecord(
            bundleID: bundleID, appPath: "/Applications/Test.app", appName: "Test", title: title,
            indexInApp: index, displayKey: display.key, frameInDisplay: frame, relativeFrame: relative,
            isMinimized: minimized
        )
    }

    static func live(
        _ bundleID: String = "com.test.editor",
        title: String,
        index: Int = 0,
        frame: Rect = Rect(x: 0, y: 0, width: 400, height: 300),
        subrole: String? = "AXStandardWindow",
        minimized: Bool = false
    ) -> WindowSnapshot {
        WindowSnapshot(
            bundleID: bundleID, appPath: "/Applications/Test.app", appName: "Test", title: title,
            indexInApp: index, frame: frame, subrole: subrole, isMinimized: minimized, isFullScreen: false
        )
    }
}

@Suite("Title similarity")
struct TitleSimilarityTests {
    @Test("identical titles score 1")
    func identical() {
        #expect(WindowMatcher.similarity("PLAN.md — vibe-station", "PLAN.md — vibe-station") == 1)
    }

    @Test("same project, different file still scores above the threshold")
    func sameProject() {
        let score = WindowMatcher.similarity("PLAN.md — vibe-station", "README.md — vibe-station")
        #expect(score >= WindowMatcher.similarityThreshold)
    }

    @Test("case and punctuation are ignored")
    func normalised() {
        #expect(WindowMatcher.similarity("Vibe-Station: Inbox", "vibe station inbox") == 1)
    }

    @Test("unrelated titles score below the threshold")
    func unrelated() {
        #expect(WindowMatcher.similarity("Inbox — Mail", "PLAN.md — vibe-station") < WindowMatcher.similarityThreshold)
    }

    @Test("empty titles never match by similarity")
    func empty() {
        #expect(WindowMatcher.similarity("", "") == 0)
        #expect(WindowMatcher.similarity("", "Inbox") == 0)
    }
}

@Suite("WindowMatcher")
struct WindowMatcherTests {
    typealias Fix = RestoreFixtures

    @Test("exact titles win over window order")
    func exactTitleFirst() {
        let records = [Fix.record(title: "alpha", index: 0), Fix.record(title: "beta", index: 1)]
        let live = [Fix.live(title: "beta", index: 0), Fix.live(title: "alpha", index: 1)]
        let result = WindowMatcher.match(records: records, live: live)
        #expect(result.matches == [
            WindowMatch(record: records[0], liveIndex: 1),
            WindowMatch(record: records[1], liveIndex: 0),
        ])
        #expect(result.unmatched.isEmpty)
    }

    @Test("a renamed window is matched by similar title before order")
    func similarTitleSecond() {
        let records = [
            Fix.record(title: "PLAN.md — vibe-station", index: 0),
            Fix.record(title: "Inbox — Mail", index: 1),
        ]
        let live = [
            Fix.live(title: "Inbox — Mail (3)", index: 0),
            Fix.live(title: "README.md — vibe-station", index: 1),
        ]
        let result = WindowMatcher.match(records: records, live: live)
        #expect(Set(result.matches) == [
            WindowMatch(record: records[0], liveIndex: 1),
            WindowMatch(record: records[1], liveIndex: 0),
        ])
    }

    @Test("left-over windows are matched by order in the app")
    func orderLast() {
        let records = [Fix.record(title: "", index: 0), Fix.record(title: "", index: 1)]
        let live = [Fix.live(title: "", index: 1), Fix.live(title: "", index: 0)]
        let result = WindowMatcher.match(records: records, live: live)
        #expect(result.matches == [
            WindowMatch(record: records[0], liveIndex: 1),
            WindowMatch(record: records[1], liveIndex: 0),
        ])
    }

    @Test("windows only match within the same app")
    func sameAppOnly() {
        let records = [Fix.record("com.a", title: "Doc")]
        let live = [Fix.live("com.b", title: "Doc")]
        let result = WindowMatcher.match(records: records, live: live)
        #expect(result.matches.isEmpty)
        #expect(result.unmatched == records)
    }

    @Test("extra saved windows are reported unmatched, extra live windows are left alone")
    func extras() {
        let records = [
            Fix.record(title: "a", index: 0),
            Fix.record(title: "b", index: 1),
            Fix.record(title: "c", index: 2),
        ]
        let live = [Fix.live(title: "a", index: 0)]
        let result = WindowMatcher.match(records: records, live: live)
        #expect(result.matches == [WindowMatch(record: records[0], liveIndex: 0)])
        #expect(result.unmatched == [records[1], records[2]])

        let more = WindowMatcher.match(records: [records[0]], live: live + [Fix.live(title: "z", index: 1)])
        #expect(more.matches.count == 1)
    }

    @Test("each live window is used at most once, even with duplicate titles")
    func noDoubleUse() {
        let records = [Fix.record(title: "Untitled", index: 0), Fix.record(title: "Untitled", index: 1)]
        let live = [Fix.live(title: "Untitled", index: 0)]
        let result = WindowMatcher.match(records: records, live: live)
        #expect(result.matches == [WindowMatch(record: records[0], liveIndex: 0)])
        #expect(result.unmatched == [records[1]])
    }
}
