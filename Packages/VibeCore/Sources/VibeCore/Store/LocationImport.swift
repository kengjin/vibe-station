import Foundation

/// The result of merging imported locations into the saved ones.
public struct ImportResult: Equatable, Sendable {
    public let locations: [Location]
    /// Imported locations for display sets that weren't saved yet.
    public let added: Int
    /// Imported locations that replaced the saved one for the same display set.
    public let replaced: Int
    /// Imported locations dropped because the import had the same display set twice.
    public let skipped: Int
}

/// Merges an import into the saved locations.
///
/// A location is identified by its display set, so an imported location for a
/// display set you already have replaces that one (keeping its id, so the
/// current location stays current). New display sets are added. Clashing
/// names get a number ("Office 2") and clashing ids a fresh UUID, so the
/// result always passes the store's validation.
public enum LocationImport {
    public static func merge(_ imported: [Location], into existing: [Location]) -> ImportResult {
        var result = existing
        var added = 0
        var replaced = 0
        var skipped = 0
        var seen = Set<LocationFingerprint>()
        for incoming in imported {
            guard seen.insert(incoming.fingerprint).inserted else {
                skipped += 1
                continue
            }
            if let index = result.firstIndex(where: { $0.fingerprint == incoming.fingerprint }) {
                let others = result.filter { $0.fingerprint != incoming.fingerprint }
                result[index] = uniquelyNamed(incoming.withID(result[index].id), among: others)
                replaced += 1
            } else {
                let id = result.contains { $0.id == incoming.id } ? UUID() : incoming.id
                result.append(uniquelyNamed(incoming.withID(id), among: result))
                added += 1
            }
        }
        return ImportResult(locations: result, added: added, replaced: replaced, skipped: skipped)
    }

    /// The location as is, or renamed "<name> 2", "<name> 3"… until no other location has its name.
    private static func uniquelyNamed(_ location: Location, among others: [Location]) -> Location {
        func taken(_ name: String) -> Bool {
            others.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        guard taken(location.name) else { return location }
        for number in 2 ... others.count + 2 {
            let suffix = " \(number)"
            let base = String(location.name.prefix(Location.maxNameLength - suffix.count))
                .trimmingCharacters(in: .whitespaces)
            let candidate = base + suffix
            if !taken(candidate), let renamed = try? location.renamed(to: candidate) {
                return renamed
            }
        }
        // Unreachable: among n names, one of n + 1 numbered candidates is always free.
        return location
    }
}
