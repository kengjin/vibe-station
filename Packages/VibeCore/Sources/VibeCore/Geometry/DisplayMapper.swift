import Foundation

/// Maps the displays a layout was saved on to the displays connected now.
///
/// Displays with the same key map to themselves. Serial-less panels whose
/// UUIDs changed are paired with current panels of the same make and model,
/// in arrangement order (left to right, then top to bottom), so the panel on
/// the left still gets the left panel's windows.
public enum DisplayMapper {
    public static func map(saved: [DisplayInfo], to current: [DisplayInfo]) -> [String: DisplayInfo] {
        var result = Dictionary(current.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let unmatchedSaved = saved.filter { result[$0.key] == nil }
        let savedKeys = Set(saved.map(\.key))
        let unmatchedCurrent = current.filter { !savedKeys.contains($0.key) }
        let currentByKind = Dictionary(grouping: unmatchedCurrent, by: \.looseKey)
        for (kind, savedGroup) in Dictionary(grouping: unmatchedSaved, by: \.looseKey) {
            let candidates = currentByKind[kind] ?? []
            for (old, new) in zip(inArrangementOrder(savedGroup), inArrangementOrder(candidates)) {
                result[old.key] = new
            }
        }
        return result
    }

    private static func inArrangementOrder(_ displays: [DisplayInfo]) -> [DisplayInfo] {
        displays.sorted { ($0.frame.x, $0.frame.y, $0.key) < ($1.frame.x, $1.frame.y, $1.key) }
    }
}
