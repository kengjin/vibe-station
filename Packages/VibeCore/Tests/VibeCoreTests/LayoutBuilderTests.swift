import Foundation
import Testing
@testable import VibeCore

private func snapshot(
    bundleID: String = "com.test.app",
    index: Int = 0,
    frame: Rect = Rect(x: 100, y: 100, width: 800, height: 600),
    subrole: String? = "AXStandardWindow",
    minimized: Bool = false,
    fullScreen: Bool = false
) -> WindowSnapshot {
    WindowSnapshot(
        bundleID: bundleID, appPath: "/Applications/Test.app", appName: "Test", title: "Window",
        indexInApp: index, frame: frame, subrole: subrole, isMinimized: minimized, isFullScreen: fullScreen
    )
}

struct LayoutFilterTests {
    private let filter = LayoutFilter()

    @Test func defaults() {
        #expect(LayoutFilter.defaultMinimumSize == 50)
        #expect(filter.minimumSize == 50)
        #expect(filter.excludedBundleIDs.isEmpty)
    }

    @Test func acceptsStandardWindow() {
        #expect(filter.accepts(snapshot()))
    }

    @Test(arguments: ["AXDialog" as String?, "AXSheet", "AXFloatingWindow", nil])
    func rejectsNonStandardSubroles(subrole: String?) {
        #expect(!filter.accepts(snapshot(subrole: subrole)))
    }

    @Test func rejectsFullScreen() {
        #expect(!filter.accepts(snapshot(fullScreen: true)))
    }

    @Test(arguments: [Rect(x: 0, y: 0, width: 49, height: 200), Rect(x: 0, y: 0, width: 200, height: 49)])
    func rejectsTiny(frame: Rect) {
        #expect(!filter.accepts(snapshot(frame: frame)))
    }

    @Test func acceptsExactlyMinimumSize() {
        #expect(filter.accepts(snapshot(frame: Rect(x: 0, y: 0, width: 50, height: 50))))
    }

    @Test func rejectsExcludedBundleID() {
        let custom = LayoutFilter(excludedBundleIDs: ["com.excluded"])
        #expect(!custom.accepts(snapshot(bundleID: "com.excluded")))
        #expect(custom.accepts(snapshot(bundleID: "com.other")))
    }

    @Test func rejectsEmptyBundleID() {
        #expect(!filter.accepts(snapshot(bundleID: "")))
    }

    @Test func acceptsMinimised() {
        #expect(filter.accepts(snapshot(minimized: true)))
    }

    @Test func customMinimumSize() {
        let custom = LayoutFilter(minimumSize: 300)
        #expect(!custom.accepts(snapshot(frame: Rect(x: 0, y: 0, width: 299, height: 400))))
    }
}

struct LayoutBuilderTests {
    private let displays = [Fixtures.builtin, Fixtures.dell]

    @Test func buildsRecordsOnAssignedDisplays() {
        let onDell = snapshot(bundleID: "b", frame: Rect(x: 2000, y: 0, width: 500, height: 400))
        let onBuiltin = snapshot(bundleID: "a")
        let layout = LayoutBuilder.build(
            from: [onDell, onBuiltin], displays: displays, filter: LayoutFilter(), capturedAt: Fixtures.fixedDate
        )
        #expect(layout.windows.map(\.bundleID) == ["a", "b"])
        #expect(layout.windows.map(\.displayKey) == [Fixtures.builtin.key, Fixtures.dell.key])
        #expect(layout.windows[1].frameInDisplay == Rect(x: 560, y: 500, width: 500, height: 400))
    }

    @Test func passesCapturedAtThrough() {
        let layout = LayoutBuilder.build(
            from: [],
            displays: displays,
            filter: LayoutFilter(),
            capturedAt: Fixtures.fixedDate
        )
        #expect(layout.capturedAt == Fixtures.fixedDate)
        #expect(layout.windows.isEmpty)
    }

    @Test func dropsEverythingWhenNoDisplays() {
        let layout = LayoutBuilder.build(
            from: [snapshot()],
            displays: [],
            filter: LayoutFilter(),
            capturedAt: Fixtures.fixedDate
        )
        #expect(layout.windows.isEmpty)
    }

    @Test func filtersRejectedWindows() {
        let snaps = [snapshot(subrole: "AXDialog"), snapshot(fullScreen: true), snapshot(index: 1)]
        let layout = LayoutBuilder.build(
            from: snaps,
            displays: displays,
            filter: LayoutFilter(),
            capturedAt: Fixtures.fixedDate
        )
        #expect(layout.windows.map(\.indexInApp) == [1])
    }

    @Test func keepsMinimisedWithFlag() {
        let layout = LayoutBuilder.build(
            from: [snapshot(minimized: true)], displays: displays, filter: LayoutFilter(),
            capturedAt: Fixtures.fixedDate
        )
        #expect(layout.windows.count == 1)
        #expect(layout.windows[0].isMinimized)
    }

    @Test func ordersByBundleIDThenIndex() {
        let order = [("b", 0), ("a", 2), ("a", 0), ("b", 1)]
        let snaps = order.map { snapshot(bundleID: $0.0, index: $0.1) }
        let layout = LayoutBuilder.build(
            from: snaps,
            displays: displays,
            filter: LayoutFilter(),
            capturedAt: Fixtures.fixedDate
        )
        #expect(layout.windows.map { "\($0.bundleID)\($0.indexInApp)" } == ["a0", "a2", "b0", "b1"])
    }
}

@Suite("LayoutFilter skip reasons")
struct LayoutFilterSkipReasonTests {
    private let filter = LayoutFilter(excludedBundleIDs: ["com.example.excluded"])

    @Test("a standard window has no skip reason")
    func standardAccepted() {
        #expect(filter.skipReason(for: snapshot()) == nil)
    }

    @Test("each rejected window reports why")
    func reasons() {
        #expect(filter.skipReason(for: snapshot(subrole: "AXDialog")) == .notStandardWindow(subrole: "AXDialog"))
        #expect(filter.skipReason(for: snapshot(subrole: nil)) == .notStandardWindow(subrole: nil))
        #expect(filter.skipReason(for: snapshot(fullScreen: true)) == .fullScreen)
        #expect(filter.skipReason(for: snapshot(frame: Rect(x: 0, y: 0, width: 49, height: 600))) == .tooSmall)
        #expect(filter.skipReason(for: snapshot(bundleID: "com.example.excluded")) == .excluded)
        #expect(filter.skipReason(for: snapshot(bundleID: "")) == .missingBundleID)
    }

    @Test("skip reasons read well in logs")
    func descriptions() {
        #expect(LayoutFilter.SkipReason.notStandardWindow(subrole: "AXDialog").description == "subrole AXDialog")
        #expect(LayoutFilter.SkipReason.notStandardWindow(subrole: nil).description == "no subrole")
        #expect(LayoutFilter.SkipReason.tooSmall.description == "smaller than minimum size")
    }
}
