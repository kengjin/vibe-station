import Foundation

public enum CatalogError: Error, Equatable, Sendable {
    case notFound
    /// Another location already has this name (compared ignoring case).
    case duplicateName(String)
    case invalidName(LocationError)
}

/// Edits to the list of saved locations. Every operation returns a new list.
public enum LocationCatalog {
    public static func adding(_ location: Location, to locations: [Location]) throws(CatalogError) -> [Location] {
        try checkUnique(location.name, in: locations, except: location.id)
        return locations + [location]
    }

    public static func renaming(
        _ id: UUID,
        to newName: String,
        in locations: [Location]
    ) throws(CatalogError) -> [Location] {
        guard let index = locations.firstIndex(where: { $0.id == id }) else { throw .notFound }
        let renamed: Location
        do {
            renamed = try locations[index].renamed(to: newName)
        } catch {
            throw .invalidName(error)
        }
        try checkUnique(renamed.name, in: locations, except: id)
        return locations.map { $0.id == id ? renamed : $0 }
    }

    public static func removing(_ id: UUID, from locations: [Location]) throws(CatalogError) -> [Location] {
        guard locations.contains(where: { $0.id == id }) else { throw .notFound }
        return locations.filter { $0.id != id }
    }

    /// Alphabetical, the way the menu lists them.
    public static func sortedForDisplay(_ locations: [Location]) -> [Location] {
        locations.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func checkUnique(_ name: String, in locations: [Location], except id: UUID) throws(CatalogError) {
        let clash = locations.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        if clash {
            throw .duplicateName(name)
        }
    }
}
