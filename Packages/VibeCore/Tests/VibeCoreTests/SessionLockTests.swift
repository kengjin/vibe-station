import Foundation
import Testing
import VibeCore

/// While the screen is locked, macOS hides app windows from Accessibility, so a
/// restore finds nothing to move and an auto-save would read a near-empty desktop.
@Suite("DisplayTracker screen lock")
struct SessionLockTests {
    let office: Location
    let laptop: Location
    let officeDisplays = [Fixtures.builtin, Fixtures.dell]

    init() throws {
        let layout = Layout(windows: [RestoreFixtures.record(title: "Doc")], capturedAt: Fixtures.fixedDate)
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell]).withLayout(layout)
        laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
    }

    private func stableOffice() -> DisplayTracker {
        DisplayTracker.initial(locations: [office, laptop]).handle(.settled(officeDisplays)).0
    }

    @Test("locking freezes auto-save without leaving the location")
    func lockFreezesAutoSave() {
        let (locked, effects) = stableOffice().handle(.sessionLocked)
        #expect(locked.isSessionLocked)
        #expect(locked.isAutoSaveAllowed == false)
        #expect(locked.currentLocation == office)
        #expect(effects.isEmpty)
        #expect(AutoSaveTicket(tracker: locked) == nil)
    }

    @Test("a settle while locked holds the restore instead of running it")
    func settleWhileLockedHolds() {
        let (locked, _) = stableOffice().handle(.sessionLocked)
        let (waking, _) = locked.handle(.reconfigurationEnded)
        let (held, effects) = waking.handle(.settled(officeDisplays))
        #expect(held.phase == .reconfiguring)
        #expect(effects.isEmpty)
    }

    @Test("unlocking after a held settle schedules one, which then restores")
    func unlockReleasesHeldRestore() {
        let (locked, _) = stableOffice().handle(.sessionLocked)
        let (waking, _) = locked.handle(.reconfigurationEnded)
        let (held, _) = waking.handle(.settled(officeDisplays))
        let (unlocked, unlockEffects) = held.handle(.sessionUnlocked)
        #expect(unlocked.isSessionLocked == false)
        #expect(unlockEffects == [.scheduleSettle(after: DisplayTracker.defaultSettleDelay)])
        let (_, effects) = unlocked.handle(.settled(officeDisplays))
        #expect(effects == [.locationEntered(office), .restoreRequested(office, launchApps: false)])
    }

    @Test("lock and unlock with no display change doesn't restore")
    func plainLockUnlock() {
        let start = stableOffice()
        let (locked, _) = start.handle(.sessionLocked)
        let (unlocked, effects) = locked.handle(.sessionUnlocked)
        #expect(effects.isEmpty)
        #expect(unlocked.isAutoSaveAllowed)
        #expect(unlocked.generation == start.generation)
    }

    @Test("the first settle after launch still enters the location while locked")
    func launchWhileLocked() {
        let (locked, _) = DisplayTracker.initial(locations: [office]).handle(.sessionLocked)
        let (next, effects) = locked.handle(.settled(officeDisplays))
        #expect(next.currentLocation == office)
        #expect(next.isAutoSaveAllowed == false)
        #expect(effects == [.locationEntered(office)])
    }

    @Test("a duplicate unlock is harmless")
    func duplicateUnlock() {
        let (unlocked, effects) = stableOffice().handle(.sessionUnlocked)
        #expect(effects.isEmpty)
        #expect(unlocked == stableOffice())
    }

    @Test("window actions stay allowed while locked, but not while displays change")
    func displayStabilityIgnoresLock() {
        let (locked, _) = stableOffice().handle(.sessionLocked)
        #expect(locked.isDisplayStable)
        let (changing, _) = locked.handle(.reconfigurationBegan)
        #expect(changing.isDisplayStable == false)
        #expect(DisplayTracker.initial(locations: [office]).isDisplayStable == false)
    }
}
