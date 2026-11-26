import Foundation
import Testing
import VibeCore

@Suite("JSON location repository")
struct JSONLocationRepositoryTests {
    private static let date = Date(timeIntervalSince1970: 1_800_000_000)

    private static let builtin = DisplayInfo(
        vendorID: 0x610,
        modelID: 0xA050,
        serialNumber: 0xFD62_6D62,
        uuid: "37D8832A-2D66-02CA-B9F7-8F30A301B230",
        isBuiltin: true,
        name: "Built-in Retina Display",
        frame: DisplayFrame(x: 0, y: 0, width: 1440, height: 932)
    )

    private static let dell = DisplayInfo(
        vendorID: 0x10AC,
        modelID: 0x42AB,
        serialNumber: 0x4C33_3132,
        uuid: "A1B2C3D4-0000-1111-2222-333344445555",
        isBuiltin: false,
        name: "DELL U4025QW",
        frame: DisplayFrame(x: 1440, y: -500, width: 5120, height: 2160)
    )

    private static func makeLocation(
        _ name: String,
        displays: [DisplayInfo],
        id: UUID = UUID()
    ) throws -> Location {
        try Location.make(
            id: id,
            name: name,
            fingerprint: LocationFingerprint(displays: displays),
            createdAt: date
        )
    }

    /// Runs `body` with a unique temp directory that is removed afterwards.
    private static func withTempDirectory(_ body: (URL) throws -> Void) rethrows {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private static func fileURL(in directory: URL) -> URL {
        directory.appendingPathComponent("locations.json")
    }

    @Test("a missing file loads as an empty list")
    func missingFileLoadsEmpty() throws {
        try Self.withTempDirectory { directory in
            let repository = JSONLocationRepository(fileURL: Self.fileURL(in: directory))
            let loaded = try repository.load()
            #expect(loaded.isEmpty)
        }
    }

    @Test("saving and loading returns equal locations")
    func roundTrip() throws {
        try Self.withTempDirectory { directory in
            let repository = JSONLocationRepository(fileURL: Self.fileURL(in: directory))
            let home = try Self.makeLocation("Home", displays: [Self.builtin, Self.dell])
            let desk = try Self.makeLocation("Desk", displays: [Self.dell])

            try repository.save([home, desk])

            let loaded = try repository.load()
            #expect(loaded == [home, desk])
        }
    }

    @Test("the file records schemaVersion 1 in an envelope")
    func fileHasSchemaVersion() throws {
        try Self.withTempDirectory { directory in
            let url = Self.fileURL(in: directory)
            let repository = JSONLocationRepository(fileURL: url)
            try repository.save([Self.makeLocation("Home", displays: [Self.builtin])])

            let data = try Data(contentsOf: url)
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            #expect(object?["schemaVersion"] as? Int == 1)
            #expect((object?["locations"] as? [Any])?.count == 1)
        }
    }

    @Test("a second save keeps the previous contents in a .bak file")
    func secondSaveCreatesBackup() throws {
        try Self.withTempDirectory { directory in
            let url = Self.fileURL(in: directory)
            let repository = JSONLocationRepository(fileURL: url)
            try repository.save([Self.makeLocation("First", displays: [Self.builtin])])
            let firstContents = try Data(contentsOf: url)

            try repository.save([Self.makeLocation("Second", displays: [Self.dell])])

            let backup = directory.appendingPathComponent("locations.json.bak")
            #expect(try Data(contentsOf: backup) == firstContents)
        }
    }

    @Test("garbage bytes are reported as corrupt")
    func garbageIsCorrupt() throws {
        try Self.withTempDirectory { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = Self.fileURL(in: directory)
            try Data([0x00, 0xFF, 0x12, 0x7B]).write(to: url)
            let repository = JSONLocationRepository(fileURL: url)

            #expect(isCorrupt(storeError { _ = try repository.load() }))
        }
    }

    @Test("a newer schemaVersion is reported as unsupported")
    func newerVersionIsUnsupported() throws {
        try Self.withTempDirectory { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = Self.fileURL(in: directory)
            try Data(#"{"schemaVersion": 99, "locations": []}"#.utf8).write(to: url)
            let repository = JSONLocationRepository(fileURL: url)

            #expect(storeError { _ = try repository.load() } == .unsupportedVersion(99))
        }
    }

    @Test("a location with a blank name is reported as corrupt")
    func blankNameIsCorrupt() throws {
        try Self.withTempDirectory { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = Self.fileURL(in: directory)
            let json = """
            {
              "schemaVersion": 1,
              "locations": [
                {
                  "id": "\(UUID().uuidString)",
                  "name": "   ",
                  "fingerprint": { "displayKeys": ["610-a050-sfd626d62"] },
                  "createdAt": "2027-01-15T08:00:00Z"
                }
              ]
            }
            """
            try Data(json.utf8).write(to: url)
            let repository = JSONLocationRepository(fileURL: url)

            #expect(isCorrupt(storeError { _ = try repository.load() }))
        }
    }

    @Test("saving two locations with the same id is corrupt and writes nothing")
    func duplicateIdsOnSave() throws {
        try Self.withTempDirectory { directory in
            let url = Self.fileURL(in: directory)
            let repository = JSONLocationRepository(fileURL: url)
            let sharedID = UUID()
            let first = try Self.makeLocation("First", displays: [Self.builtin], id: sharedID)
            let second = try Self.makeLocation("Second", displays: [Self.dell], id: sharedID)

            #expect(isCorrupt(storeError { try repository.save([first, second]) }))
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test("saving two locations with the same fingerprint is corrupt")
    func duplicateFingerprintsOnSave() throws {
        try Self.withTempDirectory { directory in
            let repository = JSONLocationRepository(fileURL: Self.fileURL(in: directory))
            let first = try Self.makeLocation("First", displays: [Self.builtin])
            let second = try Self.makeLocation("Second", displays: [Self.builtin])

            #expect(isCorrupt(storeError { try repository.save([first, second]) }))
        }
    }

    @Test("saving creates a missing parent directory")
    func saveCreatesParentDirectory() throws {
        try Self.withTempDirectory { directory in
            let nested = directory.appendingPathComponent("a/b", isDirectory: true)
            let url = Self.fileURL(in: nested)
            let repository = JSONLocationRepository(fileURL: url)

            try repository.save([Self.makeLocation("Home", displays: [Self.builtin])])

            #expect(FileManager.default.fileExists(atPath: url.path))
        }
    }

    /// Runs `body` and returns the store error it threw, if any.
    private func storeError(_ body: () throws -> Void) -> StoreError? {
        do {
            try body()
            return nil
        } catch {
            return error as? StoreError
        }
    }

    private func isCorrupt(_ error: StoreError?) -> Bool {
        if case .corrupt = error {
            return true
        }
        return false
    }
}
