import Testing
@testable import VibeCore

private let floating = Rect(x: 200, y: 200, width: 600, height: 400)
private let leftHalf = Rect(x: 0, y: 25, width: 800, height: 900)

private func focused(
    _ frame: Rect = floating,
    id: UInt32? = 7,
    isResizable: Bool = true
) -> FocusedWindow {
    FocusedWindow(id: id, bundleID: "com.test.app", frame: frame, isResizable: isResizable, isFullScreen: false)
}

private func plan(
    _ action: WindowAction,
    _ window: FocusedWindow = focused(),
    state: WindowActionState = .initial
) -> WindowActionPlan? {
    WindowActionPlanner.plan(action, window: window, screens: [SnapScreens.main], state: state)
}

struct SnapCycleTests {
    @Test func firstPressIsAHalf() {
        #expect(SnapCycle.initial.fraction(for: .leftHalf, windowID: 7, frame: floating) == .half)
    }

    @Test func repeatedPressesCycleHalfTwoThirdsThird() {
        var cycle = SnapCycle.initial
        var fractions: [SnapFraction] = []
        for _ in 0 ..< 4 {
            let fraction = cycle.fraction(for: .leftHalf, windowID: 7, frame: leftHalf)
            fractions.append(fraction)
            cycle = cycle.recording(.leftHalf, windowID: 7, frame: leftHalf, fraction: fraction)
        }
        #expect(fractions == [.half, .twoThirds, .oneThird, .half])
    }

    @Test func anotherActionWindowOrMoveResetsTheCycle() {
        let cycle = SnapCycle.initial.recording(.leftHalf, windowID: 7, frame: leftHalf, fraction: .half)
        #expect(cycle.fraction(for: .rightHalf, windowID: 7, frame: leftHalf) == .half)
        #expect(cycle.fraction(for: .leftHalf, windowID: 8, frame: leftHalf) == .half)
        #expect(cycle.fraction(for: .leftHalf, windowID: 7, frame: floating) == .half)
        #expect(cycle.fraction(for: .leftHalf, windowID: nil, frame: leftHalf) == .half)
    }

    @Test func nonCyclingActionsAlwaysUseAHalf() {
        let cycle = SnapCycle.initial.recording(.maximize, windowID: 7, frame: leftHalf, fraction: .half)
        #expect(cycle.fraction(for: .maximize, windowID: 7, frame: leftHalf) == .half)
    }

    @Test func smallDriftStillCounts() {
        let cycle = SnapCycle.initial.recording(.leftHalf, windowID: 7, frame: leftHalf, fraction: .half)
        let drifted = Rect(x: 1, y: 26, width: 799, height: 899)
        #expect(cycle.fraction(for: .leftHalf, windowID: 7, frame: drifted) == .twoThirds)
    }
}

struct FrameHistoryTests {
    @Test func remembersTheFrameBeforeTheFirstSnap() {
        let history = FrameHistory().recording(windowID: 7, before: floating, after: leftHalf)
        #expect(history.original(for: 7) == floating)
        #expect(history.snapped(for: 7) == leftHalf)
    }

    @Test func chainedSnapsKeepTheFirstOriginal() {
        let right = Rect(x: 800, y: 25, width: 800, height: 900)
        let history = FrameHistory()
            .recording(windowID: 7, before: floating, after: leftHalf)
            .recording(windowID: 7, before: leftHalf, after: right)
        #expect(history.original(for: 7) == floating)
        #expect(history.snapped(for: 7) == right)
    }

    @Test func aManualMoveStartsANewOriginal() {
        let moved = Rect(x: 50, y: 60, width: 700, height: 500)
        let history = FrameHistory()
            .recording(windowID: 7, before: floating, after: leftHalf)
            .recording(windowID: 7, before: moved, after: leftHalf)
        #expect(history.original(for: 7) == moved)
    }

    @Test func isBoundedAndDropsTheOldest() {
        var history = FrameHistory(capacity: 3)
        for id in UInt32(1) ... 4 {
            history = history.recording(windowID: id, before: floating, after: leftHalf)
        }
        #expect(history.original(for: 1) == nil)
        #expect(history.original(for: 4) == floating)
        #expect(history.count == 3)
    }

    @Test func recordingIsImmutable() {
        let empty = FrameHistory()
        _ = empty.recording(windowID: 7, before: floating, after: leftHalf)
        #expect(empty.original(for: 7) == nil)
        #expect(empty.removing(windowID: 7).count == 0)
    }
}

struct WindowActionPlannerTests {
    @Test func plansASnap() {
        #expect(plan(.leftHalf)?.target == leftHalf)
        #expect(plan(.leftHalf)?.fraction == .half)
    }

    @Test func afterApplyingRecordsHistoryAndCycle() throws {
        let first = try #require(plan(.leftHalf))
        let state = WindowActionState.initial.after(
            .leftHalf,
            window: focused(),
            fraction: first.fraction,
            final: leftHalf
        )
        #expect(state.history.original(for: 7) == floating)
        #expect(plan(.leftHalf, focused(leftHalf), state: state)?.fraction == .twoThirds)
    }

    @Test func aWindowAlreadyAtTheHalfStepsToTwoThirds() {
        let result = plan(.leftHalf, focused(leftHalf))
        #expect(result?.fraction == .twoThirds)
        #expect(result?.target == Rect(x: 0, y: 25, width: 1067, height: 900))
    }

    @Test func aMinimumWidthDoesNotStickTheCycle() {
        // An app that won't go narrower than 800 pt: the ⅓ step left it at the half.
        let state = WindowActionState.initial.after(.leftHalf, window: focused(), fraction: .oneThird, final: leftHalf)
        #expect(plan(.leftHalf, focused(leftHalf), state: state)?.fraction == .twoThirds)
    }

    @Test func nonCyclingActionsAlreadyInPlaceDoNothing() {
        #expect(plan(.maximize, focused(SnapScreens.main.visibleFrame)) == nil)
    }

    @Test func restoreGoesBackAndForgets() throws {
        let state = WindowActionState.initial.after(.leftHalf, window: focused(), fraction: .half, final: leftHalf)
        let restore = try #require(plan(.restore, focused(leftHalf), state: state))
        #expect(restore.target == floating)
        let after = state.after(.restore, window: focused(leftHalf), fraction: .half, final: floating)
        #expect(after.history.original(for: 7) == nil)
    }

    @Test func restoreWithoutHistoryDoesNothing() {
        #expect(plan(.restore) == nil)
    }

    @Test func windowsWithoutAnIDSnapButAreNotRemembered() {
        let window = focused(id: nil)
        #expect(plan(.leftHalf, window)?.target == leftHalf)
        let state = WindowActionState.initial.after(.leftHalf, window: window, fraction: .half, final: leftHalf)
        #expect(state == .initial)
    }

    @Test func fixedSizeWindowsMoveWithoutResizing() {
        let fixed = focused(isResizable: false)
        // Spanning the full height, the window is centred vertically.
        #expect(plan(.rightHalf, fixed)?.target == Rect(x: 1000, y: 275, width: 600, height: 400))
        #expect(plan(.topHalf, fixed)?.target == Rect(x: 500, y: 25, width: 600, height: 400))
        #expect(plan(.bottomLeft, fixed)?.target == Rect(x: 0, y: 525, width: 600, height: 400))
        #expect(plan(.centerHalf, fixed)?.target == Rect(x: 500, y: 275, width: 600, height: 400))
        #expect(plan(.makeLarger, fixed) == nil)
    }

    @Test func realignsWindowsThatStayedTooLarge() {
        let target = Rect(x: 1067, y: 25, width: 533, height: 900)
        let actual = Rect(x: 1067, y: 25, width: 700, height: 900)
        let fixed = WindowActionPlanner.realigned(actual: actual, target: target, screens: [SnapScreens.main])
        #expect(fixed == Rect(x: 900, y: 25, width: 700, height: 900))
    }

    @Test func noRealignWhenTheWindowFits() {
        let target = Rect(x: 0, y: 25, width: 800, height: 900)
        #expect(WindowActionPlanner.realigned(actual: target, target: target, screens: [SnapScreens.main]) == nil)
        let leftAnchored = Rect(x: 0, y: 25, width: 900, height: 900)
        #expect(WindowActionPlanner.realigned(actual: leftAnchored, target: target, screens: [SnapScreens.main]) == nil)
    }
}

struct WindowActionTests {
    @Test func rawValuesAreStable() {
        #expect(WindowAction.leftHalf.rawValue == "leftHalf")
        #expect(WindowAction.previousDisplay.rawValue == "previousDisplay")
        #expect(WindowAction.allCases.count == 23)
    }

    @Test func everyActionHasATitle() {
        #expect(WindowAction.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(WindowAction.firstTwoThirds.title == "First Two Thirds")
    }

    @Test func onlyHalvesAndQuartersCycle() {
        let cycling = WindowAction.allCases.filter(\.cycles)
        #expect(Set(cycling) == [
            .leftHalf, .rightHalf, .topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight,
        ])
    }
}
