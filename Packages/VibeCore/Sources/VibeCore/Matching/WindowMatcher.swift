import Foundation

/// A saved window paired with the live window it should move.
public struct WindowMatch: Equatable, Hashable, Sendable {
    public let record: WindowRecord
    /// Index into the live snapshot array passed to `WindowMatcher.match`.
    public let liveIndex: Int

    public init(record: WindowRecord, liveIndex: Int) {
        self.record = record
        self.liveIndex = liveIndex
    }
}

public struct MatchResult: Equatable, Sendable {
    public let matches: [WindowMatch]
    /// Saved windows with no live window left to pair with.
    public let unmatched: [WindowRecord]
}

/// Pairs saved windows with live ones, app by app.
///
/// macOS has no window ID that survives an app relaunch, so matching is
/// best effort, in three passes per app:
/// 1. identical, non-empty titles;
/// 2. similar titles (word overlap), best pairs first, e.g. an editor whose
///    title changed from "PLAN.md — vibe-station" to "README.md — vibe-station";
/// 3. whatever is left, by window order within the app.
/// Each live window is used at most once. Extra live windows are left alone.
public enum WindowMatcher {
    /// Minimum word overlap (Jaccard) for pass 2.
    public static let similarityThreshold = 0.5

    public static func match(records: [WindowRecord], live: [WindowSnapshot]) -> MatchResult {
        let liveByApp = Dictionary(grouping: live.indices, by: { live[$0].bundleID })
        var matches: [WindowMatch] = []
        var unmatched: [WindowRecord] = []
        for (bundleID, appRecords) in Dictionary(grouping: records, by: \.bundleID).sorted(by: { $0.key < $1.key }) {
            let candidates = (liveByApp[bundleID] ?? []).map { (index: $0, snapshot: live[$0]) }
            let result = matchApp(appRecords.sorted { $0.indexInApp < $1.indexInApp }, candidates: candidates)
            matches += result.matches
            unmatched += result.unmatched
        }
        return MatchResult(matches: matches, unmatched: unmatched)
    }

    /// Word-overlap similarity of two titles in 0…1. Case and punctuation are ignored.
    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let left = words(lhs)
        let right = words(rhs)
        guard !left.isEmpty, !right.isEmpty else { return 0 }
        return Double(left.intersection(right).count) / Double(left.union(right).count)
    }

    private typealias Candidate = (index: Int, snapshot: WindowSnapshot)

    private static func matchApp(_ records: [WindowRecord], candidates: [Candidate]) -> MatchResult {
        var pairs: [Int: Int] = [:] // record position -> live index
        var used = Set<Int>()
        matchExactTitles(records, candidates, &pairs, &used)
        matchSimilarTitles(records, candidates, &pairs, &used)
        matchByOrder(records, candidates, &pairs, &used)
        let matches = records.indices.compactMap { position in
            pairs[position].map { WindowMatch(record: records[position], liveIndex: $0) }
        }
        let unmatched = records.indices.filter { pairs[$0] == nil }.map { records[$0] }
        return MatchResult(matches: matches, unmatched: unmatched)
    }

    private static func matchExactTitles(
        _ records: [WindowRecord],
        _ candidates: [Candidate],
        _ pairs: inout [Int: Int],
        _ used: inout Set<Int>
    ) {
        for (position, record) in records.enumerated() where !record.title.isEmpty {
            let hit = candidates.first { !used.contains($0.index) && $0.snapshot.title == record.title }
            if let hit {
                pairs[position] = hit.index
                used.insert(hit.index)
            }
        }
    }

    private static func matchSimilarTitles(
        _ records: [WindowRecord],
        _ candidates: [Candidate],
        _ pairs: inout [Int: Int],
        _ used: inout Set<Int>
    ) {
        let scored = records.indices.filter { pairs[$0] == nil }.flatMap { position in
            candidates.filter { !used.contains($0.index) }.map { candidate in
                (position: position, index: candidate.index,
                 score: similarity(records[position].title, candidate.snapshot.title))
            }
        }
        let ranked = scored
            .filter { $0.score >= similarityThreshold }
            .sorted { ($1.score, $0.position, $0.index) < ($0.score, $1.position, $1.index) }
        for pair in ranked where pairs[pair.position] == nil && !used.contains(pair.index) {
            pairs[pair.position] = pair.index
            used.insert(pair.index)
        }
    }

    private static func matchByOrder(
        _ records: [WindowRecord],
        _ candidates: [Candidate],
        _ pairs: inout [Int: Int],
        _ used: inout Set<Int>
    ) {
        let freeRecords = records.indices.filter { pairs[$0] == nil }
        let freeLive = candidates
            .filter { !used.contains($0.index) }
            .sorted { $0.snapshot.indexInApp < $1.snapshot.indexInApp }
        for (position, candidate) in zip(freeRecords, freeLive) {
            pairs[position] = candidate.index
            used.insert(candidate.index)
        }
    }

    private static func words(_ title: String) -> Set<String> {
        Set(title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}
