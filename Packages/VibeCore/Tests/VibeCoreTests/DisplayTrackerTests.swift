import Foundation
import Testing
import VibeCore

@Suite("DisplayTracker state machine")
struct DisplayTrackerTests {
    let office: Location
    let laptop: Location

    init() throws {
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
        laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
    }

    private func tracker() -> DisplayTracker {
        DisplayTracker.initial(locations: [office, laptop])
    }

    @Test("starts in the starting phase with auto-save frozen")
    func startsFrozen() {
        let start = tracker()
        #expect(start.phase == .starting)
        #expect(start.isAutoSaveAllowed == false)
        #expect(start.menuStatus == .detecting)
    }

    @Test("settling on a known display set enters that location")
    func settleKnown() {
        let (next, effects) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(next.currentLocation == office)
        #expect(next.isAutoSaveAllowed)
        #expect(next.menuStatus == .known(name: "Office"))
        #expect(effects == [.locationEntered(office)])
    }

    @Test("settling on an unknown display set reports a new location")
    func settleUnknown() {
        let (next, effects) = tracker().handle(.settled([Fixtures.dell]))
        let fingerprint = LocationFingerprint(displays: [Fixtures.dell])
        #expect(next.currentLocation == nil)
        #expect(next.isAutoSaveAllowed)
        #expect(next.menuStatus == .newLocation(displayCount: 1))
        #expect(effects == [.unknownLocationDetected(fingerprint)])
    }

    @Test("the begin flag freezes auto-save immediately and schedules a settle")
    func beginFreezes() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let (next, effects) = stable.handle(.reconfigurationBegan)
        #expect(next.phase == .reconfiguring)
        #expect(next.isAutoSaveAllowed == false)
        #expect(next.menuStatus == .detecting)
        #expect(effects == [.scheduleSettle(after: DisplayTracker.defaultSettleDelay)])
    }

    @Test("each event in a burst re-schedules the settle (debounce)")
    func burstDebounces() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let events: [DisplayEvent] = [.reconfigurationBegan, .reconfigurationEnded, .reconfigurationBegan,
                                      .reconfigurationEnded]
        var current = stable
        for event in events {
            let (next, effects) = current.handle(event)
            #expect(effects == [.scheduleSettle(after: DisplayTracker.defaultSettleDelay)])
            #expect(next.phase == .reconfiguring)
            current = next
        }
    }

    @Test("unplug then settle moves from Office to Laptop")
    func unplugToLaptop() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let (reconfiguring, _) = stable.handle(.reconfigurationBegan)
        let (next, effects) = reconfiguring.handle(.settled([Fixtures.builtin]))
        #expect(next.currentLocation == laptop)
        #expect(effects == [.locationEntered(laptop)])
    }

    @Test("a blip that settles back on the same location still re-enters it")
    func blipReentersSameLocation() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let (reconfiguring, _) = stable.handle(.reconfigurationBegan)
        let (next, effects) = reconfiguring.handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(next.currentLocation == office)
        #expect(effects == [.locationEntered(office)])
    }

    @Test("a duplicate settle while already stable on the same location is ignored")
    func duplicateSettleIgnored() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let (next, effects) = stable.handle(.settled([Fixtures.dell, Fixtures.builtin]))
        #expect(next == stable)
        #expect(effects.isEmpty)
    }

    @Test("settling with no displays (all asleep) stays frozen and waits again")
    func emptySettleWaits() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        let (reconfiguring, _) = stable.handle(.reconfigurationBegan)
        let (next, effects) = reconfiguring.handle(.settled([]))
        #expect(next.phase == .reconfiguring)
        #expect(next.isAutoSaveAllowed == false)
        #expect(effects == [.scheduleSettle(after: DisplayTracker.defaultSettleDelay)])
    }

    @Test("naming the current unknown location makes it known without re-entering it")
    func namingUnknownLocation() throws {
        let (unknown, _) = tracker().handle(.settled([Fixtures.dell]))
        let clamshell = try Fixtures.location("Clamshell", displays: [Fixtures.dell])
        let (next, effects) = unknown.handle(.locationsUpdated([office, laptop, clamshell]))
        #expect(next.currentLocation == clamshell)
        #expect(next.menuStatus == .known(name: "Clamshell"))
        #expect(effects.isEmpty)
    }

    @Test("updating locations while reconfiguring keeps auto-save frozen")
    func locationsUpdatedWhileReconfiguring() {
        let (reconfiguring, _) = tracker().handle(.reconfigurationBegan)
        let (next, effects) = reconfiguring.handle(.locationsUpdated([office]))
        #expect(next.phase == .reconfiguring)
        #expect(next.locations == [office])
        #expect(effects.isEmpty)
    }

    @Test("the current displays are exposed once stable")
    func currentDisplays() {
        let (stable, _) = tracker().handle(.settled([Fixtures.builtin, Fixtures.dell]))
        #expect(stable.currentDisplays == [Fixtures.builtin, Fixtures.dell])
        #expect(tracker().currentDisplays.isEmpty)
    }
}

@Suite("MenuBarStatus")
struct MenuBarStatusTests {
    @Test("titles for each status")
    func titles() {
        #expect(MenuBarStatus.detecting.title == "Detecting…")
        #expect(MenuBarStatus.newLocation(displayCount: 2).title == "New location")
        #expect(MenuBarStatus.known(name: "Office").title == "Office")
    }

    @Test("only a new location asks to be named")
    func needsName() {
        #expect(MenuBarStatus.newLocation(displayCount: 1).needsName)
        #expect(MenuBarStatus.detecting.needsName == false)
        #expect(MenuBarStatus.known(name: "Office").needsName == false)
    }

    @Test("version is non-empty")
    func versionIsNonEmpty() {
        #expect(!VibeCore.version.isEmpty)
        #expect(VibeCore.appName == "Vibe Station")
    }
}
