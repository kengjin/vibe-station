import Testing
@testable import VibeCore

private let screens = SnapScreens.all
private let main = SnapScreens.main
private let portrait = SnapScreens.portrait

private func zone(_ x: Double, _ y: Double) -> SnapZone? {
    guard let screen = SnapZoneResolver.screen(containing: Point(x: x, y: y), in: screens) else { return nil }
    return SnapZoneResolver.zone(at: Point(x: x, y: y), on: screen, screens: screens)
}

private func action(_ zone: SnapZone, _ x: Double, _ y: Double, on screen: ScreenArea = main) -> WindowAction? {
    SnapZoneResolver.action(for: zone, at: Point(x: x, y: y), on: screen, config: .standard)
}

struct SnapZoneResolverTests {
    @Test func screenContainingTheCursor() {
        #expect(SnapZoneResolver.screen(containing: Point(x: 1700, y: 0), in: screens) == portrait)
        #expect(SnapZoneResolver.screen(containing: Point(x: 1599, y: 999), in: screens) == main)
        #expect(SnapZoneResolver.screen(containing: Point(x: 5000, y: 0), in: screens) == nil)
    }

    @Test func edges() {
        #expect(zone(2, 500) == .left)
        #expect(zone(800, 2) == .top)
        #expect(zone(800, 998) == .bottom)
        #expect(zone(2797, 500) == .right)
        #expect(zone(800, 500) == nil)
        #expect(zone(10, 500) == nil)
    }

    @Test func cornersReachFromEitherEdge() {
        #expect(zone(2, 10) == .topLeft)
        #expect(zone(15, 3) == .topLeft)
        // Corners reach 60 pt along each edge.
        #expect(zone(55, 2) == .topLeft)
        #expect(zone(2, 55) == .topLeft)
        #expect(zone(70, 2) == .top)
        #expect(zone(2, 70) == .left)
        #expect(zone(2, 990) == .bottomLeft)
        #expect(zone(2797, -195) == .topRight)
        #expect(zone(2797, 1595) == .bottomRight)
    }

    @Test func edgesSharedWithAnotherScreenDoNotSnap() {
        // Main's right edge runs into the portrait screen; portrait's left edge into main.
        #expect(zone(1598, 500) == nil)
        #expect(zone(1601, 500) == nil)
        // Above main is the upper-left screen only for x < 0, so main's top edge still snaps.
        #expect(zone(800, 1) == .top)
    }

    @Test func cornersNextToASharedEdgeReachFurtherAlongTheTop() {
        // Main's right edge runs into the portrait screen, so its top-right corner can only be
        // reached along the top edge; it reaches 140 pt instead of 60.
        #expect(zone(1470, 2) == .topRight)
        #expect(zone(1450, 2) == .top)
        #expect(zone(1470, 997) == .bottomRight)
    }

    @Test func laptopWithAMonitorToItsLeft() {
        let laptop = ScreenArea(
            frame: Rect(x: 0, y: 0, width: 1920, height: 1243),
            visibleFrame: Rect(x: 0, y: 38, width: 1920, height: 1205)
        )
        let monitor = ScreenArea(
            frame: Rect(x: -3840, y: -377, width: 3840, height: 1620),
            visibleFrame: Rect(x: -3840, y: -377, width: 3840, height: 1620)
        )
        let both = [laptop, monitor]
        func zone(_ x: Double, _ y: Double, on screen: ScreenArea) -> SnapZone? {
            SnapZoneResolver.zone(at: Point(x: x, y: y), on: screen, screens: both)
        }
        #expect(zone(130, 0, on: laptop) == .topLeft)
        #expect(zone(130, 1242, on: laptop) == .bottomLeft)
        #expect(zone(1910, 0, on: laptop) == .topRight)
        #expect(zone(500, 0, on: laptop) == .top)
        #expect(zone(-3840, -377, on: monitor) == .topLeft)
        // The laptop starts 377 pt lower, so the monitor's right edge is free at its top.
        #expect(zone(-50, -377, on: monitor) == .topRight)
        #expect(zone(-80, -377, on: monitor) == .top)
    }

    @Test func singleActionsAndNone() {
        #expect(action(.top, 800, 2) == .maximize)
        #expect(action(.topLeft, 2, 2) == .topLeft)
        let off = SnapAreaConfig.standard.setting(.top, to: .none)
        #expect(SnapZoneResolver.action(for: .top, at: Point(x: 800, y: 2), on: main, config: off) == nil)
    }

    @Test func sideHalvesBecomeTopOrBottomHalvesNearCorners() {
        #expect(action(.left, 2, 500) == .leftHalf)
        #expect(action(.left, 2, 100) == .topHalf)
        #expect(action(.left, 2, 900) == .bottomHalf)
        #expect(action(.right, 2797, 700, on: portrait) == .rightHalf)
        #expect(action(.right, 2797, -100, on: portrait) == .topHalf)
    }

    @Test func thirdsWidenTowardTheCenter() {
        #expect(action(.bottom, 100, 998) == .firstThird)
        #expect(action(.bottom, 400, 998) == .firstTwoThirds)
        #expect(action(.bottom, 800, 998) == .centerThird)
        #expect(action(.bottom, 1200, 998) == .lastTwoThirds)
        #expect(action(.bottom, 1500, 998) == .lastThird)
    }

    @Test func compoundsOutsideTheirZonesDoNothing() {
        #expect(SnapZoneResolver.action(
            for: .top, at: Point(x: 800, y: 2), on: main,
            config: SnapAreaConfig(storedActions: [:]).forcing(.top, to: .halfWithCornerHalves)
        ) == nil)
    }
}

struct SnapAreaConfigTests {
    @Test func defaults() {
        let config = SnapAreaConfig.standard
        #expect(config.action(for: .topLeft) == .action(.topLeft))
        #expect(config.action(for: .bottomRight) == .action(.bottomRight))
        #expect(config.action(for: .top) == .action(.maximize))
        #expect(config.action(for: .left) == .halfWithCornerHalves)
        #expect(config.action(for: .right) == .halfWithCornerHalves)
        #expect(config.action(for: .bottom) == .thirdsTowardCenter)
        #expect(config.isEnabled && config.restoresSizeOnUnsnap)
        #expect(!config.hapticFeedback && !config.animatesFootprint)
    }

    @Test func storedActionsRoundTrip() {
        let config = SnapAreaConfig.standard.setting(.top, to: .action(.almostMaximize)).setting(.left, to: .none)
        #expect(SnapAreaConfig(storedActions: config.storedActions) == config)
    }

    @Test func damagedStoredValuesFallBackToDefaults() {
        let config = SnapAreaConfig(storedActions: [
            "top": "bogus",
            "left": "thirdsTowardCenter",
            "right": "restore",
            "nowhere": "maximize",
            "bottom": "centerThird",
        ])
        #expect(config.action(for: .top) == .action(.maximize))
        #expect(config.action(for: .left) == .halfWithCornerHalves)
        #expect(config.action(for: .right) == .halfWithCornerHalves)
        #expect(config.action(for: .bottom) == .action(.centerThird))
    }

    @Test func settingADisallowedActionIsIgnored() {
        #expect(SnapAreaConfig.standard.setting(.top, to: .halfWithCornerHalves)
            .action(for: .top) == .action(.maximize))
    }

    @Test func togglesAreCopiedNotMutated() {
        let standard = SnapAreaConfig.standard
        let changed = standard.with(isEnabled: false, hapticFeedback: true)
        #expect(!changed.isEnabled && changed.hapticFeedback && changed.restoresSizeOnUnsnap)
        #expect(standard.isEnabled && !standard.hapticFeedback)
    }

    @Test func optionsFitTheZone() {
        let left = SnapZoneAction.options(for: .left)
        let bottom = SnapZoneAction.options(for: .bottom)
        let corner = SnapZoneAction.options(for: .topLeft)
        #expect(left.first == SnapZoneAction.none)
        #expect(left.contains(.halfWithCornerHalves) && !left.contains(.thirdsTowardCenter))
        #expect(bottom.contains(.thirdsTowardCenter) && !bottom.contains(.halfWithCornerHalves))
        #expect(!corner.contains(.halfWithCornerHalves) && !corner.contains(.thirdsTowardCenter))
        #expect(!left.contains(.action(.restore)) && !left.contains(.action(.nextDisplay)))
        #expect(left.contains(.action(.maximize)))
    }

    @Test func rawValuesRoundTripAndHaveTitles() {
        for zone in SnapZone.allCases {
            for option in SnapZoneAction.options(for: zone) {
                #expect(SnapZoneAction(rawValue: option.rawValue) == option)
                #expect(!option.title.isEmpty)
            }
        }
        #expect(SnapZoneAction(rawValue: "nonsense") == nil)
    }

    @Test func snappableActions() {
        #expect(WindowAction.maximize.isSnappable)
        #expect(!WindowAction.restore.isSnappable)
        #expect(!WindowAction.makeLarger.isSnappable)
        #expect(!WindowAction.previousDisplay.isSnappable)
    }
}
