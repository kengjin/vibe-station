import Foundation
import Testing
import VibeCore

@Suite("Display keys and location fingerprints")
struct FingerprintTests {
    @Test("a display with a serial number is keyed by vendor, model and serial")
    func keyUsesSerial() {
        #expect(Fixtures.dell.key == "10ac-42ab-s4c333132")
    }

    @Test("a display that reports serial 0 is keyed by its UUID instead")
    func keyFallsBackToUUID() {
        let panel = Fixtures.noSerialPanel(uuid: "ABCD-1234", x: 0)
        #expect(panel.key == "22f0-101-uABCD-1234")
    }

    @Test("two identical serial-0 panels get different keys")
    func identicalPanelsDiffer() {
        let left = Fixtures.noSerialPanel(uuid: "LEFT-UUID", x: 0)
        let right = Fixtures.noSerialPanel(uuid: "RIGHT-UUID", x: 1920)
        #expect(left.key != right.key)
    }

    @Test("the fingerprint does not depend on display order")
    func orderIndependent() {
        let first = LocationFingerprint(displays: [Fixtures.builtin, Fixtures.dell])
        let second = LocationFingerprint(displays: [Fixtures.dell, Fixtures.builtin])
        #expect(first == second)
        #expect(first.id == second.id)
    }

    @Test("the fingerprint ignores position and resolution changes")
    func ignoresGeometry() {
        let moved = DisplayInfo(
            vendorID: Fixtures.dell.vendorID,
            modelID: Fixtures.dell.modelID,
            serialNumber: Fixtures.dell.serialNumber,
            uuid: Fixtures.dell.uuid,
            isBuiltin: false,
            name: Fixtures.dell.name,
            frame: DisplayFrame(x: -3840, y: 0, width: 3840, height: 1620)
        )
        #expect(LocationFingerprint(displays: [moved]) == LocationFingerprint(displays: [Fixtures.dell]))
    }

    @Test("clamshell (no built-in screen) is a different location from lid open")
    func clamshellDiffers() {
        let lidOpen = LocationFingerprint(displays: [Fixtures.builtin, Fixtures.dell])
        let clamshell = LocationFingerprint(displays: [Fixtures.dell])
        #expect(lidOpen != clamshell)
        #expect(clamshell.displayCount == 1)
    }

    @Test("the fingerprint survives a JSON round trip")
    func codableRoundTrip() throws {
        let fingerprint = LocationFingerprint(displays: [Fixtures.builtin, Fixtures.dell])
        let data = try JSONEncoder().encode(fingerprint)
        #expect(try JSONDecoder().decode(LocationFingerprint.self, from: data) == fingerprint)
    }

    @Test("decoding a fingerprint with no display keys fails")
    func emptyFingerprintRejected() {
        let json = Data(#"{"displayKeys":[]}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LocationFingerprint.self, from: json)
        }
    }
}

@Suite("Locations")
struct LocationTests {
    @Test("names are trimmed")
    func nameTrimmed() throws {
        let location = try Fixtures.location("  Office  ", displays: [Fixtures.dell])
        #expect(location.name == "Office")
    }

    @Test("blank names are rejected", arguments: ["", "   ", "\n\t"])
    func blankNameRejected(name: String) {
        #expect(throws: LocationError.emptyName) {
            try Fixtures.location(name, displays: [Fixtures.dell])
        }
    }

    @Test("names longer than the limit are rejected")
    func longNameRejected() {
        let name = String(repeating: "x", count: Location.maxNameLength + 1)
        #expect(throws: LocationError.nameTooLong(limit: Location.maxNameLength)) {
            try Fixtures.location(name, displays: [Fixtures.dell])
        }
    }

    @Test("renaming returns a new value and keeps the original unchanged")
    func renameIsImmutable() throws {
        let original = try Fixtures.location("Office", displays: [Fixtures.dell])
        let renamed = try original.renamed(to: "Studio")
        #expect(original.name == "Office")
        #expect(renamed.name == "Studio")
        #expect(renamed.id == original.id)
        #expect(renamed.fingerprint == original.fingerprint)
    }

    @Test("matching finds the location with the same fingerprint")
    func matchFindsLocation() throws {
        let office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
        let laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
        let current = LocationFingerprint(displays: [Fixtures.dell, Fixtures.builtin])
        #expect(LocationMatcher.match(current, in: [laptop, office]) == office)
    }

    @Test("matching returns nil for an unknown set of displays")
    func matchReturnsNil() throws {
        let laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
        #expect(LocationMatcher.match(LocationFingerprint(displays: [Fixtures.dell]), in: [laptop]) == nil)
    }
}
