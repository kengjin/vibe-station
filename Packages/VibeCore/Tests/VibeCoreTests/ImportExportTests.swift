import Foundation
import Testing
import VibeCore

@Suite("Location codec")
struct LocationCodecTests {
    @Test("exported data imports back to the same locations")
    func roundTrip() throws {
        let layout = Layout(windows: [RestoreFixtures.record(title: "Doc")], capturedAt: Fixtures.fixedDate)
        let office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell]).withLayout(layout)
        let data = try LocationCodec.encode([office])
        #expect(try LocationCodec.decode(data) == [office])
    }

    @Test("data that isn't a locations file is refused")
    func garbage() {
        #expect(throws: StoreError.self) {
            try LocationCodec.decode(Data("{\"hello\": 1}".utf8))
        }
    }

    @Test("a file from a newer version is refused")
    func newer() {
        #expect(throws: StoreError.unsupportedVersion(7)) {
            try LocationCodec.decode(Data("{\"schemaVersion\": 7, \"locations\": []}".utf8))
        }
    }
}

@Suite("Import merge")
struct ImportMergeTests {
    let office: Location
    let laptop: Location

    init() throws {
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
        laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
    }

    @Test("new display sets are added")
    func adds() {
        let result = LocationImport.merge([laptop], into: [office])
        #expect(result.locations.map(\.name) == ["Office", "Laptop"])
        #expect(result.added == 1)
        #expect(result.replaced == 0)
    }

    @Test("an imported location for a display set you already have replaces it, keeping its identity")
    func replaces() throws {
        let layout = Layout(windows: [RestoreFixtures.record(title: "Doc")], capturedAt: Fixtures.fixedDate)
        let incoming = try Fixtures.location("Work", displays: [Fixtures.dell, Fixtures.builtin]).withLayout(layout)
        let result = LocationImport.merge([incoming], into: [office, laptop])
        #expect(result.locations.map(\.name) == ["Work", "Laptop"])
        #expect(result.locations[0].id == office.id)
        #expect(result.locations[0].layout == layout)
        #expect(result.replaced == 1)
    }

    @Test("a clashing name on a different display set gets a number")
    func renamesClash() throws {
        let other = try Fixtures.location("office", displays: [Fixtures.dell])
        let result = LocationImport.merge([other], into: [office])
        #expect(result.locations.map(\.name) == ["Office", "office 2"])
    }

    @Test("a clashing id on a different display set gets a new id")
    func newIDOnClash() throws {
        let clash = try Fixtures.location("Desk", displays: [Fixtures.dell], id: office.id)
        let result = LocationImport.merge([clash], into: [office])
        #expect(result.locations.count == 2)
        #expect(Set(result.locations.map(\.id)).count == 2)
    }

    @Test("duplicate display sets inside the import keep the first")
    func duplicatesInImport() throws {
        let again = try Fixtures.location("Laptop again", displays: [Fixtures.builtin])
        let result = LocationImport.merge([laptop, again], into: [])
        #expect(result.locations.map(\.name) == ["Laptop"])
        #expect(result.skipped == 1)
    }

    @Test("numbered names still fit the length limit")
    func longNames() throws {
        let long = String(repeating: "a", count: Location.maxNameLength)
        let first = try Fixtures.location(long, displays: [Fixtures.dell])
        let second = try Fixtures.location(long, displays: [Fixtures.builtin])
        let result = LocationImport.merge([second], into: [first])
        let renamed = try #require(result.locations.last)
        #expect(renamed.name.count <= Location.maxNameLength)
        #expect(renamed.name.hasSuffix(" 2"))
    }
}

@Suite("Excluded apps in restore")
struct ExcludedRestoreTests {
    typealias Fix = RestoreFixtures

    @Test("an excluded app's saved windows are ignored, not reported missing")
    func ignored() {
        let record = Fix.record("com.skip", title: "Doc")
        let plan = RestorePlanner.plan(
            layout: Layout(windows: [record], capturedAt: Fixtures.fixedDate),
            live: [Fix.live("com.skip", title: "Doc")],
            runningBundleIDs: ["com.skip"],
            displays: [Fixtures.builtin, Fixtures.dell],
            filter: LayoutFilter(excludedBundleIDs: ["com.skip"])
        )
        #expect(plan.moves.isEmpty)
        #expect(plan.windowNotFound.isEmpty)
        #expect(plan.appNotRunning.isEmpty)
        #expect(plan.alreadyInPlace == 0)
    }
}

@Suite("Excluded app list")
struct ExcludedAppListTests {
    @Test("entries are trimmed, de-duplicated and sorted; blanks are dropped")
    func normalised() {
        #expect(LayoutFilter.normalizedExclusions([" com.b ", "com.a", "", "com.b", "  "]) == ["com.a", "com.b"])
    }

    @Test("entries that can't be bundle IDs are dropped")
    func invalid() {
        #expect(LayoutFilter.normalizedExclusions(["com.ok", "has space", String(repeating: "x", count: 300)])
            == ["com.ok"])
    }
}
