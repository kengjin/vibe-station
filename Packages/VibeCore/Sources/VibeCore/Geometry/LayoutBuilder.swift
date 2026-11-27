import Foundation

/// Decides which windows are worth saving.
public struct LayoutFilter: Equatable, Sendable {
    public static let defaultMinimumSize: Double = 50
    /// The subrole of a normal window. Module-visible so synthetic snapshots use the same spelling.
    static let standardSubrole = "AXStandardWindow"

    public let minimumSize: Double
    public let excludedBundleIDs: Set<String>

    public init(minimumSize: Double = defaultMinimumSize, excludedBundleIDs: Set<String> = []) {
        self.minimumSize = minimumSize
        self.excludedBundleIDs = excludedBundleIDs
    }

    /// Longest bundle ID accepted in the excluded-apps list.
    public static let maxBundleIDLength = 255

    /// Cleans a user-edited exclusion list: trims, drops blanks and anything
    /// that can't be a bundle ID, removes duplicates, sorts.
    public static func normalizedExclusions(_ raw: [String]) -> [String] {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        let cleaned = raw
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { id in
                !id.isEmpty && id.count <= maxBundleIDLength
                    && id.unicodeScalars.allSatisfy(allowed.contains)
            }
        return Set(cleaned).sorted()
    }

    /// Why a window isn't saved. Logged on each save to explain missing windows.
    public enum SkipReason: Equatable, Sendable, CustomStringConvertible {
        case notStandardWindow(subrole: String?)
        case fullScreen
        case missingBundleID
        case excluded
        case tooSmall
        case badFrame

        public var description: String {
            switch self {
            case let .notStandardWindow(subrole): subrole.map { "subrole \($0)" } ?? "no subrole"
            case .fullScreen: "full screen"
            case .missingBundleID: "no bundle ID"
            case .excluded: "excluded app"
            case .tooSmall: "smaller than minimum size"
            case .badFrame: "unusable frame"
            }
        }
    }

    /// True if the window should be saved: a standard, non-full-screen window of
    /// an included app that is at least `minimumSize` in both dimensions.
    public func accepts(_ snapshot: WindowSnapshot) -> Bool {
        skipReason(for: snapshot) == nil
    }

    /// Nil if the window should be saved, otherwise the first reason it isn't.
    public func skipReason(for snapshot: WindowSnapshot) -> SkipReason? {
        if snapshot.subrole != Self.standardSubrole {
            return .notStandardWindow(subrole: snapshot.subrole)
        }
        if snapshot.isFullScreen {
            return .fullScreen
        }
        if snapshot.bundleID.isEmpty {
            return .missingBundleID
        }
        if excludedBundleIDs.contains(snapshot.bundleID) {
            return .excluded
        }
        if !snapshot.frame.isPlausibleFrame {
            return .badFrame
        }
        if snapshot.frame.width < minimumSize || snapshot.frame.height < minimumSize {
            return .tooSmall
        }
        return nil
    }
}

public enum LayoutBuilder {
    /// Keeps accepted windows, assigns each to a display and records it.
    /// Output is sorted by bundle ID, then `indexInApp`, so saves are stable.
    public static func build(
        from snapshots: [WindowSnapshot],
        displays: [DisplayInfo],
        filter: LayoutFilter,
        capturedAt: Date
    ) -> Layout {
        let records = snapshots
            .filter(filter.accepts)
            .sorted { ($0.bundleID, $0.indexInApp) < ($1.bundleID, $1.indexInApp) }
            .compactMap { snapshot -> WindowRecord? in
                guard let display = LayoutGeometry.display(for: snapshot.frame, in: displays) else { return nil }
                return LayoutGeometry.record(for: snapshot, on: display)
            }
        return Layout(windows: records, capturedAt: capturedAt, displays: displays)
    }
}
