import Foundation
import Testing
import VibeCore

@Suite("DisplayTracker automation")
struct DisplayTrackerAutomationTests {
    let office: Location
    let laptop: Location

    init() throws {
        let layout = Layout(windows: [RestoreFixtures.record(title: "Doc")], capturedAt: Fixtures.fixedDate)
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell]).withLayout(layout)
        laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
    }

    private func stableOffice() -> DisplayTracker {
        DisplayTracker.initial(locations: [office, laptop]).handle(.settled([Fixtures.builtin, Fixtures.dell])).0
    }

    @Test("the first settle after launch enters the location but doesn't restore")
    func noRestoreAtLaunch() {
        let (_, effects) = DisplayTracker.initial(locations: [office]).handle(.settled([
            Fixtures.builtin,
            Fixtures.dell,
        ]))
        #expect(effects == [.locationEntered(office)])
    }

    @Test("reconnecting to a location with a saved layout asks for a restore")
    func restoreOnReconnect() {
        let (reconfiguring, _) = stableOffice().handle(.reconfigurationBegan)
        let (_, effects) = reconfiguring.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        // Same location as before the change (a quick replug), so nothing is launched.
        #expect(effects == [.locationEntered(office), .restoreRequested(office, launchApps: false)])
    }

    @Test("a location with no saved layout isn't restored")
    func noLayoutNoRestore() {
        let (reconfiguring, _) = stableOffice().handle(.reconfigurationBegan)
        let (_, effects) = reconfiguring.handle(.settled([Fixtures.builtin]))
        #expect(effects == [.locationEntered(laptop)])
    }

    @Test("every reconfiguration event bumps the generation; settles and renames don't")
    func generation() {
        let start = stableOffice()
        let (began, _) = start.handle(.reconfigurationBegan)
        let (ended, _) = began.handle(.reconfigurationEnded)
        let (settled, _) = ended.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let (relabelled, _) = settled.handle(.locationsUpdated([office]))
        #expect(began.generation == start.generation + 1)
        #expect(ended.generation == start.generation + 2)
        #expect(settled.generation == ended.generation)
        #expect(relabelled.generation == ended.generation)
    }
}

@Suite("Auto-save ticket")
struct AutoSaveTicketTests {
    let office: Location

    init() throws {
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
    }

    private func stable(on displays: [DisplayInfo]) -> DisplayTracker {
        DisplayTracker.initial(locations: [office]).handle(.settled(displays)).0
    }

    @Test("no ticket while starting, reconfiguring, or on an unknown location")
    func noTicket() {
        #expect(AutoSaveTicket(tracker: .initial(locations: [office])) == nil)
        #expect(AutoSaveTicket(
            tracker: stable(on: [Fixtures.builtin, Fixtures.dell]).handle(.reconfigurationBegan).0
        ) ==
            nil)
        #expect(AutoSaveTicket(tracker: stable(on: [Fixtures.dell])) == nil)
    }

    @Test("a ticket stays valid while nothing changes")
    func valid() throws {
        let tracker = stable(on: [Fixtures.builtin, Fixtures.dell])
        let ticket = try #require(AutoSaveTicket(tracker: tracker))
        #expect(ticket.locationID == office.id)
        #expect(ticket.isValid(in: tracker))
    }

    @Test("a ticket is void once displays start changing, even if they come back")
    func voidAfterReconfiguration() throws {
        let tracker = stable(on: [Fixtures.builtin, Fixtures.dell])
        let ticket = try #require(AutoSaveTicket(tracker: tracker))
        let (reconfiguring, _) = tracker.handle(.reconfigurationBegan)
        let (back, _) = reconfiguring.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(!ticket.isValid(in: reconfiguring))
        #expect(!ticket.isValid(in: back))
    }
}

@Suite("Auto-save policy")
struct AutoSavePolicyTests {
    typealias Fix = RestoreFixtures
    let office: Location

    init() throws {
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
    }

    private func layout(_ records: [WindowRecord], at date: Date = Fixtures.fixedDate) -> Layout {
        Layout(windows: records, capturedAt: date)
    }

    @Test("a changed layout is written")
    func changed() {
        let old = layout([Fix.record(title: "Doc")])
        let new = layout([Fix.record(title: "Doc", frame: Rect(x: 5, y: 5, width: 800, height: 600))])
        #expect(AutoSavePolicy.layoutToWrite(new, replacing: old) == new)
        #expect(AutoSavePolicy.layoutToWrite(new, replacing: nil) == new)
    }

    @Test("the same windows at a later time aren't rewritten")
    func unchanged() {
        let old = layout([Fix.record(title: "Doc")])
        let new = layout([Fix.record(title: "Doc")], at: Fixtures.fixedDate.addingTimeInterval(60))
        #expect(AutoSavePolicy.layoutToWrite(new, replacing: old) == nil)
    }

    @Test("an empty layout never overwrites anything")
    func emptyNeverWritten() {
        #expect(AutoSavePolicy.layoutToWrite(layout([]), replacing: layout([Fix.record(title: "Doc")])) == nil)
        #expect(AutoSavePolicy.layoutToWrite(layout([]), replacing: nil) == nil)
    }

    @Test("windows are only saved while the live displays still match the location")
    func displaysMustMatch() {
        #expect(AutoSavePolicy.displaysMatch(office, live: [Fixtures.dell, Fixtures.builtin]))
        #expect(!AutoSavePolicy.displaysMatch(office, live: [Fixtures.builtin]))
    }
}

@Suite("Launch planner")
struct LaunchPlannerTests {
    typealias Fix = RestoreFixtures

    private func record(_ bundleID: String, path: String = "/Applications/Test.app") -> WindowRecord {
        WindowRecord(
            bundleID: bundleID, appPath: path, appName: bundleID, title: "", indexInApp: 0,
            displayKey: Fixtures.builtin.key, frameInDisplay: Rect(x: 0, y: 0, width: 100, height: 100),
            relativeFrame: Rect(x: 0, y: 0, width: 0.1, height: 0.1), isMinimized: false
        )
    }

    @Test("each app is launched once, in layout order")
    func uniqueInOrder() {
        let apps = LaunchPlanner.apps(
            toLaunch: [record("com.b"), record("com.a"), record("com.b")],
            excluding: []
        )
        #expect(apps.map(\.bundleID) == ["com.b", "com.a"])
        #expect(apps.first == AppToLaunch(bundleID: "com.b", appPath: "/Applications/Test.app", appName: "com.b"))
    }

    @Test("excluded apps and Vibe Station itself are never launched")
    func excluded() {
        let apps = LaunchPlanner.apps(
            toLaunch: [record("com.a"), record("com.skip"), record(VibeCore.bundleID)],
            excluding: ["com.skip"]
        )
        #expect(apps.map(\.bundleID) == ["com.a"])
    }

    @Test("paths that aren't absolute .app bundles are rejected")
    func invalidPaths() {
        let apps = LaunchPlanner.apps(
            toLaunch: [
                record("com.rel", path: "Applications/Test.app"),
                record("com.bin", path: "/usr/bin/true"),
                record("com.dots", path: "/Applications/../tmp/Evil.app"),
                record("com.ok", path: "/System/Applications/Notes.app"),
            ],
            excluding: []
        )
        #expect(apps.map(\.bundleID) == ["com.ok"])
    }
}

@Suite("RestoreSummary with launches")
struct RestoreSummaryLaunchTests {
    @Test("launched and failed apps are counted, and failures aren't double-counted as not running")
    func launches() {
        let plan = RestorePlan(
            moves: [],
            alreadyInPlace: 0,
            appNotRunning: [RestoreFixtures.record("com.fail", title: "A")],
            windowNotFound: []
        )
        let launch = LaunchReport(launched: ["com.a", "com.b"], failed: ["com.fail"])
        let summary = RestoreSummary(plan: plan, outcomes: [.moved, .moved, .moved], launch: launch)
        #expect(summary.text == "Restored 3 windows · 2 apps launched · 1 app couldn't be launched")
    }
}
