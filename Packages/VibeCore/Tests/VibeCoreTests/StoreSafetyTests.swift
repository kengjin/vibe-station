import Foundation
import Testing
import VibeCore

@Suite("Store safety")
struct StoreSafetyTests {
    private static func withStore(_ body: (JSONLocationRepository, URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("locations.json")
        try body(JSONLocationRepository(fileURL: url), directory)
    }

    private static func contents(of directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    @Test("an unreadable file is moved aside, intact, so a later save can't overwrite it")
    func setAside() throws {
        try Self.withStore { store, directory in
            let garbage = Data("not json".utf8)
            try garbage.write(to: store.fileURL)
            #expect(throws: StoreError.self) { try store.load() }
            let setAside = try store.setAsideUnreadableFile()
            let name = try #require(setAside)
            #expect(name.hasPrefix("locations.json.unreadable-"))
            let moved = try Data(contentsOf: directory.appendingPathComponent(name))
            #expect(moved == garbage)
            #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
            try store.save([Fixtures.location("Home", displays: [Fixtures.builtin])])
            let afterSave = try Data(contentsOf: directory.appendingPathComponent(name))
            #expect(afterSave == garbage)
        }
    }

    @Test("with no file there's nothing to set aside")
    func nothingToSetAside() throws {
        try Self.withStore { store, _ in
            let setAside = try store.setAsideUnreadableFile()
            #expect(setAside == nil)
        }
    }

    @Test("a save replaces the backup only once the new copy exists")
    func backupReplaced() throws {
        try Self.withStore { store, directory in
            try store.save([Fixtures.location("First", displays: [Fixtures.builtin])])
            try store.save([Fixtures.location("Second", displays: [Fixtures.dell])])
            try store.save([Fixtures.location("Third", displays: [Fixtures.dell])])
            let backup = try JSONLocationRepository(fileURL: directory.appendingPathComponent("locations.json.bak"))
                .load()
            #expect(backup.map(\.name) == ["Second"])
            let files = try Self.contents(of: directory)
            #expect(files == ["locations.json", "locations.json.bak"])
        }
    }
}
