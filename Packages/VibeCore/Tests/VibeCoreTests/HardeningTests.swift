import Foundation
import Testing
import VibeCore

@Suite("Restore on re-entry")
struct ReentryTests {
    let office: Location
    let laptop: Location

    init() throws {
        let layout = Layout(windows: [RestoreFixtures.record(title: "Doc")], capturedAt: Fixtures.fixedDate)
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell]).withLayout(layout)
        laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin]).withLayout(layout)
    }

    private func stable(on displays: [DisplayInfo]) -> DisplayTracker {
        DisplayTracker.initial(locations: [office, laptop]).handle(.settled(displays)).0
    }

    @Test("arriving from another location restores and launches missing apps")
    func fromElsewhere() {
        let (reconfiguring, _) = stable(on: [Fixtures.builtin]).handle(.reconfigurationBegan)
        let (_, effects) = reconfiguring.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(effects.contains(.restoreRequested(office, launchApps: true)))
    }

    @Test("coming back to the same location (wake, a display blip) restores without launching apps")
    func sameLocation() {
        let (reconfiguring, _) = stable(on: [Fixtures.builtin, Fixtures.dell]).handle(.reconfigurationBegan)
        let (_, effects) = reconfiguring.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(effects.contains(.restoreRequested(office, launchApps: false)))
    }

    @Test("passing through an unnamed display set still counts as arriving from elsewhere")
    func viaUnknown() {
        let (away, _) = stable(on: [Fixtures.builtin, Fixtures.dell]).handle(.reconfigurationBegan)
        let (unknown, _) = away.handle(.settled([Fixtures.dell]))
        let (back, _) = unknown.handle(.reconfigurationBegan)
        let (_, effects) = back.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(effects.contains(.restoreRequested(office, launchApps: true)))
    }
}

@Suite("Identical serial-less monitors")
struct IdenticalMonitorTests {
    private static func panel(_ uuid: String, x: Double) -> DisplayInfo {
        Fixtures.noSerialPanel(uuid: uuid, x: x)
    }

    let left = panel("LEFT-OLD", x: 1440)
    let right = panel("RIGHT-OLD", x: 3360)
    let newLeft = panel("LEFT-NEW", x: 1440)
    let newRight = panel("RIGHT-NEW", x: 3360)

    @Test("a location still matches after the panels' UUIDs change")
    func looseMatch() throws {
        let desk = try Fixtures.location("Desk", displays: [Fixtures.builtin, left, right])
        let now = LocationFingerprint(displays: [Fixtures.builtin, newLeft, newRight])
        #expect(LocationMatcher.match(now, in: [desk]) == desk)
    }

    @Test("an exact match wins over a loose one")
    func exactFirst() throws {
        let old = try Fixtures.location("Old", displays: [Fixtures.builtin, left, right])
        let exact = try Fixtures.location("Exact", displays: [Fixtures.builtin, newLeft, newRight])
        let now = LocationFingerprint(displays: [Fixtures.builtin, newLeft, newRight])
        #expect(LocationMatcher.match(now, in: [old, exact]) == exact)
    }

    @Test("if two locations match loosely, neither is picked")
    func ambiguous() throws {
        let first = try Fixtures.location("A", displays: [left, right])
        let second = try Fixtures.location("B", displays: [Self.panel("X", x: 0), Self.panel("Y", x: 1920)])
        let now = LocationFingerprint(displays: [newLeft, newRight])
        #expect(LocationMatcher.match(now, in: [first, second]) == nil)
    }

    @Test("a different number of panels doesn't match")
    func countMatters() throws {
        let desk = try Fixtures.location("Desk", displays: [left, right])
        #expect(LocationMatcher.match(LocationFingerprint(displays: [newLeft]), in: [desk]) == nil)
    }

    @Test("monitors with serial numbers never match loosely")
    func serialsAreExact() throws {
        let office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
        let otherDell = DisplayInfo(
            vendorID: Fixtures.dell.vendorID, modelID: Fixtures.dell.modelID, serialNumber: 0x1234,
            uuid: "OTHER", isBuiltin: false, name: "DELL", frame: Fixtures.dell.frame
        )
        let now = LocationFingerprint(displays: [Fixtures.builtin, otherDell])
        #expect(LocationMatcher.match(now, in: [office]) == nil)
    }

    @Test("auto-save still runs on a loosely matched location")
    func autoSaveAllowed() throws {
        let desk = try Fixtures.location("Desk", displays: [left, right])
        #expect(AutoSavePolicy.displaysMatch(desk, live: [newLeft, newRight]))
    }

    @Test("saved panels map to the current ones by their place in the arrangement")
    func mapsByArrangement() {
        let map = DisplayMapper.map(saved: [right, left], to: [newRight, newLeft])
        #expect(map[left.key] == newLeft)
        #expect(map[right.key] == newRight)
    }

    @Test("a window saved on the right panel is restored to the right panel")
    func restoreUsesMapping() {
        let snapshot = RestoreFixtures.live(title: "Doc", frame: Rect(x: 3460, y: 100, width: 800, height: 600))
        let record = LayoutGeometry.record(for: snapshot, on: right)
        let layout = Layout(windows: [record], capturedAt: Fixtures.fixedDate, displays: [left, right])
        let plan = RestorePlanner.plan(
            layout: layout,
            live: [RestoreFixtures.live(title: "Doc")],
            runningBundleIDs: ["com.test.editor"],
            displays: [newLeft, newRight],
            filter: LayoutFilter()
        )
        #expect(plan.moves.first?.target == Rect(x: 3460, y: 100, width: 800, height: 600))
    }

    @Test("layouts remember the displays they were saved on, and old files still load")
    func layoutDisplays() throws {
        let layout = LayoutBuilder.build(
            from: [], displays: [left, right], filter: LayoutFilter(), capturedAt: Fixtures.fixedDate
        )
        #expect(layout.displays == [left, right])
        let old = Data(#"{"windows": [], "capturedAt": 0}"#.utf8)
        #expect(try JSONDecoder().decode(Layout.self, from: old).displays == nil)
    }
}
