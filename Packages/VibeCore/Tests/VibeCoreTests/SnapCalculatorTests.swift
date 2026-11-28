import Testing
@testable import VibeCore

/// Screens used by the window-action tests. Frames are in AX (top-left) coordinates.
enum SnapScreens {
    /// 1600×1000 main screen: 25 pt menu bar, 75 pt Dock at the bottom.
    static let main = ScreenArea(
        frame: Rect(x: 0, y: 0, width: 1600, height: 1000),
        visibleFrame: Rect(x: 0, y: 25, width: 1600, height: 900)
    )
    /// Portrait screen to the right, raised 200 pt; 30 pt menu bar.
    static let portrait = ScreenArea(
        frame: Rect(x: 1600, y: -200, width: 1200, height: 1800),
        visibleFrame: Rect(x: 1600, y: -170, width: 1200, height: 1770)
    )
    /// Screen above and to the left of the main one (negative coordinates).
    static let upperLeft = ScreenArea(
        frame: Rect(x: -1920, y: -1080, width: 1920, height: 1080),
        visibleFrame: Rect(x: -1920, y: -1055, width: 1920, height: 1055)
    )
    static let all = [main, portrait, upperLeft]
}

private let window = Rect(x: 200, y: 200, width: 600, height: 400)

private func target(
    _ action: WindowAction,
    _ frame: Rect = window,
    screens: [ScreenArea] = [SnapScreens.main],
    fraction: SnapFraction = .half
) -> Rect? {
    SnapCalculator.target(for: action, window: frame, screens: screens, fraction: fraction)
}

struct SnapCalculatorHalvesTests {
    @Test func leftAndRightHalves() {
        #expect(target(.leftHalf) == Rect(x: 0, y: 25, width: 800, height: 900))
        #expect(target(.rightHalf) == Rect(x: 800, y: 25, width: 800, height: 900))
    }

    @Test func topAndBottomHalves() {
        #expect(target(.topHalf) == Rect(x: 0, y: 25, width: 1600, height: 450))
        #expect(target(.bottomHalf) == Rect(x: 0, y: 475, width: 1600, height: 450))
    }

    @Test func centerHalf() {
        #expect(target(.centerHalf) == Rect(x: 400, y: 25, width: 800, height: 900))
    }

    @Test func fractionsWidenAndNarrowHalves() {
        #expect(target(.leftHalf, fraction: .twoThirds) == Rect(x: 0, y: 25, width: 1067, height: 900))
        #expect(target(.rightHalf, fraction: .oneThird) == Rect(x: 1067, y: 25, width: 533, height: 900))
        #expect(target(.bottomHalf, fraction: .twoThirds) == Rect(x: 0, y: 325, width: 1600, height: 600))
    }

    @Test func oddWidthsLeaveNoGapBetweenHalves() throws {
        let odd = ScreenArea(
            frame: Rect(x: 0, y: 0, width: 1511, height: 982),
            visibleFrame: Rect(x: 0, y: 33, width: 1511, height: 949)
        )
        let left = try #require(target(.leftHalf, screens: [odd]))
        let right = try #require(target(.rightHalf, screens: [odd]))
        #expect(left.x + left.width == right.x)
        #expect(right.x + right.width == 1511)
    }
}

struct SnapCalculatorQuartersAndThirdsTests {
    @Test func quarters() {
        #expect(target(.topLeft) == Rect(x: 0, y: 25, width: 800, height: 450))
        #expect(target(.topRight) == Rect(x: 800, y: 25, width: 800, height: 450))
        #expect(target(.bottomLeft) == Rect(x: 0, y: 475, width: 800, height: 450))
        #expect(target(.bottomRight) == Rect(x: 800, y: 475, width: 800, height: 450))
    }

    @Test func quartersCycleWidthOnly() {
        #expect(target(.topRight, fraction: .oneThird) == Rect(x: 1067, y: 25, width: 533, height: 450))
    }

    @Test func landscapeThirdsRunLeftToRight() {
        #expect(target(.firstThird) == Rect(x: 0, y: 25, width: 533, height: 900))
        #expect(target(.centerThird) == Rect(x: 533, y: 25, width: 534, height: 900))
        #expect(target(.lastThird) == Rect(x: 1067, y: 25, width: 533, height: 900))
        #expect(target(.firstTwoThirds) == Rect(x: 0, y: 25, width: 1067, height: 900))
        #expect(target(.lastTwoThirds) == Rect(x: 533, y: 25, width: 1067, height: 900))
    }

    @Test func portraitThirdsRunTopToBottom() {
        let onPortrait = Rect(x: 1700, y: 0, width: 500, height: 500)
        let screens = SnapScreens.all
        #expect(target(.firstThird, onPortrait, screens: screens) == Rect(x: 1600, y: -170, width: 1200, height: 590))
        #expect(target(.lastTwoThirds, onPortrait, screens: screens) == Rect(
            x: 1600, y: 420, width: 1200, height: 1180
        ))
    }
}

struct SnapCalculatorSizeTests {
    @Test func maximizeVariants() {
        #expect(target(.maximize) == SnapScreens.main.visibleFrame)
        #expect(target(.almostMaximize) == Rect(x: 80, y: 70, width: 1440, height: 810))
        #expect(target(.maximizeHeight) == Rect(x: 200, y: 25, width: 600, height: 900))
    }

    @Test func centerKeepsSize() {
        #expect(target(.center) == Rect(x: 500, y: 275, width: 600, height: 400))
    }

    @Test func centerNeverResizes() {
        let tall = Rect(x: 100, y: 0, width: 600, height: 1200)
        #expect(target(.center, tall) == Rect(x: 500, y: 25, width: 600, height: 1200))
    }

    @Test func makeSmallerShrinksFromBothSidesWhenFloating() {
        #expect(target(.makeSmaller) == Rect(x: 230, y: 230, width: 540, height: 340))
    }

    @Test func makeLargerGrowsFromBothSidesWhenFloating() {
        #expect(target(.makeLarger) == Rect(x: 170, y: 170, width: 660, height: 460))
    }

    @Test func resizingKeepsEdgesThatTouchTheScreen() {
        let left = Rect(x: 0, y: 25, width: 800, height: 900)
        #expect(target(.makeSmaller, left) == Rect(x: 0, y: 55, width: 740, height: 840))
        let right = Rect(x: 800, y: 25, width: 800, height: 900)
        #expect(target(.makeLarger, right) == Rect(x: 740, y: 25, width: 860, height: 900))
    }

    @Test func resizingStopsAtTheLimits() {
        let tiny = Rect(x: 300, y: 300, width: 210, height: 160)
        #expect(target(.makeSmaller, tiny) == Rect(x: 305, y: 305, width: 200, height: 150))
        #expect(target(.makeLarger, SnapScreens.main.visibleFrame) == SnapScreens.main.visibleFrame)
    }

    @Test func restoreIsNotAGeometricAction() {
        #expect(target(.restore) == nil)
    }
}

struct SnapCalculatorDisplayTests {
    @Test func screenForWindowPicksLargestOverlap() {
        let straddling = Rect(x: 1400, y: 100, width: 600, height: 300)
        #expect(SnapCalculator.screen(for: straddling, in: SnapScreens.all) == SnapScreens.portrait)
    }

    @Test func screenForOffscreenWindowPicksNearest() {
        let lost = Rect(x: 5000, y: 100, width: 100, height: 100)
        #expect(SnapCalculator.screen(for: lost, in: SnapScreens.all) == SnapScreens.portrait)
    }

    @Test func actionsUseTheWindowsScreen() {
        let onUpperLeft = Rect(x: -1000, y: -900, width: 400, height: 300)
        #expect(target(.leftHalf, onUpperLeft, screens: SnapScreens.all) == Rect(
            x: -1920, y: -1055, width: 960, height: 1055
        ))
    }

    @Test func nextDisplayKeepsRelativePosition() {
        let leftHalf = Rect(x: 0, y: 25, width: 800, height: 900)
        #expect(target(.nextDisplay, leftHalf, screens: SnapScreens.all) == Rect(
            x: 1600, y: -170, width: 600, height: 1770
        ))
    }

    @Test func displayOrderWrapsAround() {
        let onPortrait = Rect(x: 1600, y: -170, width: 1200, height: 1770)
        #expect(target(.nextDisplay, onPortrait, screens: SnapScreens.all) == SnapScreens.upperLeft.visibleFrame)
        #expect(target(.previousDisplay, window, screens: SnapScreens.all) == Rect(
            x: -1680, y: -850, width: 720, height: 469
        ))
    }

    @Test func displayMovesNeedTwoScreens() {
        #expect(target(.nextDisplay) == nil)
        #expect(target(.previousDisplay) == nil)
    }

    @Test func noScreensMeansNoTarget() {
        #expect(target(.leftHalf, screens: []) == nil)
    }
}
