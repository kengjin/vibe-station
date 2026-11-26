import Testing
@testable import VibeCore

private func snapshot(_ frame: Rect, bundleID: String = "com.test.app", index: Int = 0) -> WindowSnapshot {
    WindowSnapshot(
        bundleID: bundleID, appPath: "/Applications/Test.app", appName: "Test", title: "Window",
        indexInApp: index, frame: frame, subrole: "AXStandardWindow", isMinimized: false, isFullScreen: false
    )
}

private func resized(_ display: DisplayInfo, to frame: Rect) -> DisplayInfo {
    DisplayInfo(
        vendorID: display.vendorID, modelID: display.modelID, serialNumber: display.serialNumber,
        uuid: display.uuid, isBuiltin: display.isBuiltin, name: display.name, frame: frame
    )
}

struct LayoutGeometryDisplayTests {
    private let displays = [Fixtures.builtin, Fixtures.dell]

    @Test func windowFullyOnOneDisplay() {
        let frame = Rect(x: 100, y: 100, width: 800, height: 600)
        #expect(LayoutGeometry.display(for: frame, in: displays)?.key == Fixtures.builtin.key)
    }

    @Test func straddlingPicksLargerOverlap() {
        // 300 pt on builtin (x 1140..1440), 700 pt on dell.
        let frame = Rect(x: 1140, y: 100, width: 1000, height: 500)
        #expect(LayoutGeometry.display(for: frame, in: displays)?.key == Fixtures.dell.key)
        // 700 pt on builtin, 300 on dell.
        let other = Rect(x: 740, y: 100, width: 1000, height: 500)
        #expect(LayoutGeometry.display(for: other, in: displays)?.key == Fixtures.builtin.key)
    }

    @Test func windowAboveBuiltinTopOnDellNegativeY() {
        let frame = Rect(x: 2000, y: -400, width: 800, height: 300)
        #expect(LayoutGeometry.display(for: frame, in: displays)?.key == Fixtures.dell.key)
    }

    @Test func offscreenPicksNearestDisplay() {
        let farBelowBuiltin = Rect(x: 100, y: 1500, width: 400, height: 300)
        #expect(LayoutGeometry.display(for: farBelowBuiltin, in: displays)?.key == Fixtures.builtin.key)
        let farRight = Rect(x: 9000, y: 0, width: 400, height: 300)
        #expect(LayoutGeometry.display(for: farRight, in: displays)?.key == Fixtures.dell.key)
    }

    @Test func emptyDisplaysReturnsNil() {
        #expect(LayoutGeometry.display(for: Rect(x: 0, y: 0, width: 10, height: 10), in: []) == nil)
    }

    @Test func tiePrefersEarlierDisplay() {
        let left = Fixtures.noSerialPanel(uuid: "A", x: 0)
        let right = Fixtures.noSerialPanel(uuid: "B", x: 1920)
        let frame = Rect(x: 1820, y: 0, width: 200, height: 100)
        #expect(LayoutGeometry.display(for: frame, in: [left, right])?.key == left.key)
        #expect(LayoutGeometry.display(for: frame, in: [right, left])?.key == right.key)
    }

    @Test func offscreenEquidistantPrefersEarlier() {
        let left = Fixtures.noSerialPanel(uuid: "A", x: 0)
        let right = Fixtures.noSerialPanel(uuid: "B", x: 4000)
        let frame = Rect(x: 2900, y: 0, width: 200, height: 100) // centre 3000: 1080 from a, 1000 from b
        let mid = Rect(x: 2860, y: 0, width: 200, height: 100) // centre 2960: 1040 from a (1920), 1040 from b (4000)
        #expect(LayoutGeometry.display(for: mid, in: [left, right])?.key == left.key)
        #expect(LayoutGeometry.display(for: frame, in: [left, right])?.key == right.key)
    }
}

struct LayoutGeometryRecordTests {
    @Test func recordOffsetsAndRelativeFractions() {
        let frame = Rect(x: 3000, y: 100, width: 1280, height: 540)
        let record = LayoutGeometry.record(for: snapshot(frame, bundleID: "com.x", index: 2), on: Fixtures.dell)
        #expect(record.frameInDisplay == Rect(x: 1560, y: 600, width: 1280, height: 540))
        #expect(record.relativeFrame == Rect(x: 0.3046875, y: 600.0 / 2160.0, width: 0.25, height: 0.25))
        #expect(record.displayKey == Fixtures.dell.key)
        #expect(record.bundleID == "com.x")
        #expect(record.indexInApp == 2)
        #expect(record.appPath == "/Applications/Test.app")
        #expect(record.appName == "Test")
        #expect(record.title == "Window")
        #expect(!record.isMinimized)
    }

    @Test func recordPreservesMinimised() {
        let snap = WindowSnapshot(
            bundleID: "a", appPath: "p", appName: "n", title: "t", indexInApp: 0,
            frame: Rect(x: 0, y: 0, width: 100, height: 100), subrole: "AXStandardWindow",
            isMinimized: true, isFullScreen: false
        )
        #expect(LayoutGeometry.record(for: snap, on: Fixtures.builtin).isMinimized)
    }

    @Test func zeroSizeDisplayGivesZeroRelative() {
        let zero = resized(Fixtures.builtin, to: Rect(x: 10, y: 20, width: 0, height: 0))
        let record = LayoutGeometry.record(for: snapshot(Rect(x: 15, y: 25, width: 50, height: 60)), on: zero)
        #expect(record.relativeFrame == Rect(x: 0, y: 0, width: 0, height: 0))
        #expect(record.frameInDisplay == Rect(x: 5, y: 5, width: 50, height: 60))
    }
}

private let roundTripFrames = [Rect(x: 100, y: 100, width: 800, height: 600)] + [Rect(
    x: 2000,
    y: -400,
    width: 800,
    height: 300
)] + [Rect(x: 1440, y: -500, width: 5120, height: 2160)]

struct LayoutGeometryAbsoluteTests {
    @Test(arguments: roundTripFrames)
    func roundTripsOnSameDisplay(frame: Rect) {
        let display = frame.x >= 1440 ? Fixtures.dell : Fixtures.builtin
        let record = LayoutGeometry.record(for: snapshot(frame), on: display)
        #expect(LayoutGeometry.absoluteFrame(for: record, on: display) == frame)
    }

    @Test func scalesRelativelyWhenDisplayShrank() {
        let frame = Rect(x: 1440 + 1280, y: -500 + 540, width: 2560, height: 1080)
        let record = LayoutGeometry.record(for: snapshot(frame), on: Fixtures.dell)
        let small = resized(Fixtures.dell, to: Rect(x: 1440, y: -500, width: 2560, height: 1080))
        #expect(LayoutGeometry.absoluteFrame(for: record, on: small)
            == Rect(x: 1440 + 640, y: -500 + 270, width: 1280, height: 540))
    }

    @Test func scalesRelativelyWhenSavedFrameNoLongerFits() {
        // Fits width but overflows height of the shrunk display.
        let frame = Rect(x: 1440, y: -500 + 1000, width: 1000, height: 1000)
        let record = LayoutGeometry.record(for: snapshot(frame), on: Fixtures.dell)
        let short = resized(Fixtures.dell, to: Rect(x: 0, y: 0, width: 5120, height: 1080))
        #expect(LayoutGeometry.absoluteFrame(for: record, on: short)
            == Rect(x: 0, y: 500, width: 1000, height: 500))
    }

    @Test func movedDisplayKeepsInDisplayPosition() {
        let record = LayoutGeometry.record(
            for: snapshot(Rect(x: 1540, y: 150, width: 700, height: 500)), on: Fixtures.dell
        )
        let moved = resized(Fixtures.dell, to: Rect(x: -5120, y: 300, width: 5120, height: 2160))
        // frameInDisplay = (100, 650)
        #expect(LayoutGeometry.absoluteFrame(for: record, on: moved) == Rect(x: -5020, y: 950, width: 700, height: 500))
    }

    @Test func toleratesOnePointOverflow() {
        let record = WindowRecord(
            bundleID: "a", appPath: "p", appName: "n", title: "t", indexInApp: 0, displayKey: "k",
            frameInDisplay: Rect(x: -1, y: 0, width: 1441, height: 932),
            relativeFrame: Rect(x: 0, y: 0, width: 0.5, height: 0.5), isMinimized: false
        )
        #expect(LayoutGeometry.absoluteFrame(for: record, on: Fixtures.builtin)
            == Rect(x: -1, y: 0, width: 1441, height: 932))
    }

    @Test func roundsToWholePoints() {
        let record = WindowRecord(
            bundleID: "a", appPath: "p", appName: "n", title: "t", indexInApp: 0, displayKey: "k",
            frameInDisplay: Rect(x: 5000, y: 0, width: 100, height: 100),
            relativeFrame: Rect(x: 0.333, y: 0.1, width: 0.5, height: 0.25), isMinimized: false
        )
        // Does not fit 1440x932, so relative: 0.333*1440 = 479.52, 93.2, 720, 233
        #expect(LayoutGeometry.absoluteFrame(for: record, on: Fixtures.builtin)
            == Rect(x: 480, y: 93, width: 720, height: 233))
    }
}
