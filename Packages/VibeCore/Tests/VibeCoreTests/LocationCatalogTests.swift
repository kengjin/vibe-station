import Foundation
import Testing
import VibeCore

@Suite("LocationCatalog")
struct LocationCatalogTests {
    let office: Location
    let home: Location
    let laptop: Location

    init() throws {
        office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell])
        home = try Fixtures.location("Home", displays: [Fixtures.dell])
        laptop = try Fixtures.location("Laptop", displays: [Fixtures.builtin])
    }

    private var all: [Location] {
        [office, home, laptop]
    }

    @Test("adding appends the location")
    func add() throws {
        let result = try LocationCatalog.adding(laptop, to: [office, home])
        #expect(result.map(\.name) == ["Office", "Home", "Laptop"])
    }

    @Test("names must be unique, ignoring case and spaces")
    func addDuplicate() throws {
        let clash = try Fixtures.location("  office ", displays: [Fixtures.builtin])
        #expect(throws: CatalogError.duplicateName("office")) {
            try LocationCatalog.adding(clash, to: all)
        }
    }

    @Test("renaming changes only that location and keeps its order")
    func rename() throws {
        let result = try LocationCatalog.renaming(home.id, to: "Home desk", in: all)
        #expect(result.map(\.name) == ["Office", "Home desk", "Laptop"])
        #expect(result[1].id == home.id)
        #expect(result[1].fingerprint == home.fingerprint)
    }

    @Test("renaming to another location's name is refused")
    func renameDuplicate() {
        #expect(throws: CatalogError.duplicateName("Laptop")) {
            try LocationCatalog.renaming(home.id, to: "Laptop", in: all)
        }
    }

    @Test("a location can be renamed to a different capitalisation of its own name")
    func renameSelfCase() throws {
        let result = try LocationCatalog.renaming(home.id, to: "HOME", in: all)
        #expect(result[1].name == "HOME")
    }

    @Test("renaming validates the name")
    func renameInvalid() {
        #expect(throws: CatalogError.invalidName(.emptyName)) {
            try LocationCatalog.renaming(home.id, to: "  ", in: all)
        }
    }

    @Test("renaming or removing an unknown location fails")
    func notFound() {
        #expect(throws: CatalogError.notFound) {
            try LocationCatalog.renaming(UUID(), to: "X", in: all)
        }
        #expect(throws: CatalogError.notFound) {
            try LocationCatalog.removing(UUID(), from: all)
        }
    }

    @Test("removing drops only that location")
    func remove() throws {
        let result = try LocationCatalog.removing(office.id, from: all)
        #expect(result.map(\.name) == ["Home", "Laptop"])
    }

    @Test("the menu lists locations alphabetically")
    func sorted() {
        #expect(LocationCatalog.sortedForDisplay(all).map(\.name) == ["Home", "Laptop", "Office"])
    }
}
