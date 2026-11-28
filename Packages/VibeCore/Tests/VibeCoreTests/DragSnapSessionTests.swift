import Testing
@testable import VibeCore

private let frame = Rect(x: 200, y: 200, width: 600, height: 400)
private let titleBar = Point(x: 500, y: 210)
private let movedFrame = Rect(x: 220, y: 210, width: 600, height: 400)
private let movedCursor = Point(x: 520, y: 220)
private let context = DragSnapContext(screens: SnapScreens.all, config: .standard)

private func start(
    snapped: Rect? = nil,
    original: Rect? = nil,
    config: SnapAreaConfig = .standard
) -> DragSnapSession {
    let window = FocusedWindow(id: 7, bundleID: "com.test.app", frame: frame, isResizable: true, isFullScreen: false)
    let start = DragStart(window: window, cursor: titleBar, snappedFrame: snapped, originalFrame: original)
    return DragSnapSession.idle.began(start, context: DragSnapContext(screens: SnapScreens.all, config: config))
}

/// Starts a drag and moves the window once, so the session knows it's a move.
private func moving(snapped: Rect? = nil, original: Rect? = nil) -> (DragSnapSession, [DragSnapEffect]) {
    start(snapped: snapped, original: original).dragged(to: movedCursor, windowFrame: movedFrame)
}

struct DragSnapSessionTests {
    @Test func clickWithoutMovingDoesNothing() {
        let session = start()
        #expect(session.needsWindowFrame)
        let (still, effects) = session.dragged(to: titleBar, windowFrame: frame)
        #expect(effects.isEmpty)
        #expect(still.needsWindowFrame)
        #expect(still.ended().1.isEmpty)
    }

    @Test func waitsForTheWindowFrame() {
        let (session, effects) = start().dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        #expect(effects.isEmpty)
        #expect(session.needsWindowFrame)
    }

    @Test func movingIntoAZoneShowsTheFootprintAndSnapsOnRelease() {
        let (session, first) = moving()
        #expect(first.isEmpty)
        #expect(!session.needsWindowFrame)
        let (inZone, shown) = session.dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        #expect(shown == [.showFootprint(SnapScreens.main.visibleFrame)])
        let (done, ended) = inZone.ended()
        #expect(ended == [.hideFootprint, .snap(.maximize, target: SnapScreens.main.visibleFrame, before: frame)])
        #expect(done == .idle)
    }

    @Test func footprintIsOnlySentWhenItChanges() {
        let (inZone, _) = moving().0.dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        #expect(inZone.dragged(to: Point(x: 820, y: 3), windowFrame: nil).1.isEmpty)
    }

    @Test func footprintFollowsTheCursorAlongTheBottomEdge() {
        let (first, firstThird) = moving().0.dragged(to: Point(x: 100, y: 998), windowFrame: nil)
        #expect(firstThird == [.showFootprint(Rect(x: 0, y: 25, width: 533, height: 900))])
        let (_, twoThirds) = first.dragged(to: Point(x: 400, y: 998), windowFrame: nil)
        #expect(twoThirds == [.showFootprint(Rect(x: 0, y: 25, width: 1067, height: 900))])
    }

    @Test func draggingBackOutCancels() {
        let (inZone, _) = moving().0.dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        let (out, hidden) = inZone.dragged(to: Point(x: 800, y: 500), windowFrame: nil)
        #expect(hidden == [.hideFootprint])
        #expect(out.ended().1.isEmpty)
    }

    @Test func leavingEveryScreenCancels() {
        let (inZone, _) = moving().0.dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        #expect(inZone.dragged(to: Point(x: 9000, y: 9000), windowFrame: nil).1 == [.hideFootprint])
    }

    @Test func resizingIsIgnored() {
        let resized = Rect(x: 200, y: 200, width: 650, height: 400)
        let (session, effects) = start().dragged(to: Point(x: 850, y: 400), windowFrame: resized)
        #expect(effects.isEmpty)
        #expect(!session.needsWindowFrame)
        #expect(session.dragged(to: Point(x: 800, y: 2), windowFrame: nil).1.isEmpty)
        #expect(session.ended().1.isEmpty)
    }

    @Test func unsnappingRestoresTheOriginalSizeUnderTheCursor() {
        let original = Rect(x: 300, y: 300, width: 500, height: 300)
        let (session, effects) = moving(snapped: frame, original: original)
        // The cursor was half-way along the title bar, so it stays half-way along the restored one.
        let restored = Rect(x: 270, y: 210, width: 500, height: 300)
        #expect(effects == [.restoreSize(restored)])
        let (inZone, _) = session.dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        #expect(inZone.ended().1.last == .snap(.maximize, target: SnapScreens.main.visibleFrame, before: restored))
    }

    @Test func unsnapsEvenIfTheWindowHadStartedMovingWhenFirstRead() {
        // The window was read a few points after the drag began, so it no longer matches
        // the snapped frame exactly; its size still does.
        let snapped = Rect(x: 190, y: 195, width: 600, height: 400)
        let original = Rect(x: 300, y: 300, width: 500, height: 300)
        #expect(moving(snapped: snapped, original: original).1 == [.restoreSize(Rect(
            x: 270,
            y: 210,
            width: 500,
            height: 300
        ))])
    }

    @Test func noUnsnapWhenTheWindowWasResizedSinceItsSnap() {
        let elsewhere = Rect(x: 0, y: 25, width: 800, height: 900)
        #expect(moving(snapped: elsewhere, original: Rect(x: 1, y: 1, width: 300, height: 300)).1.isEmpty)
    }

    @Test func noUnsnapWhenTurnedOff() {
        let config = SnapAreaConfig.standard.with(restoresSizeOnUnsnap: false)
        let original = Rect(x: 300, y: 300, width: 500, height: 300)
        let session = start(snapped: frame, original: original, config: config)
        #expect(session.dragged(to: movedCursor, windowFrame: movedFrame).1.isEmpty)
    }

    @Test func sizeDependentActionsUseTheWindowSize() {
        let config = SnapAreaConfig.standard.setting(.top, to: .action(.maximizeHeight))
        let (session, _) = start(config: config).dragged(to: movedCursor, windowFrame: movedFrame)
        let (_, effects) = session.dragged(to: Point(x: 800, y: 2), windowFrame: nil)
        #expect(effects == [.showFootprint(Rect(x: 500, y: 25, width: 600, height: 900))])
    }

    @Test func idleIgnoresEvents() {
        #expect(DragSnapSession.idle.dragged(to: titleBar, windowFrame: frame).1.isEmpty)
        #expect(DragSnapSession.idle.ended().1.isEmpty)
        #expect(!DragSnapSession.idle.needsWindowFrame)
        #expect(context.config == .standard)
    }
}
