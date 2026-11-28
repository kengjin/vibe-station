import Foundation

/// Remembers the last cycling action, so pressing it again steps ½ → ⅔ → ⅓.
public struct SnapCycle: Equatable, Sendable {
    private let action: WindowAction?
    private let windowID: UInt32?
    private let frame: Rect?
    private let lastFraction: SnapFraction

    /// Frames this close (in points) to the last result count as untouched.
    static let tolerance: Double = 2

    public static let initial = Self(action: nil, windowID: nil, frame: nil, lastFraction: .half)

    /// The fraction to use now. A repeat of the last cycling action on the same window,
    /// still where that action left it, advances; anything else starts at a half.
    public func fraction(for action: WindowAction, windowID: UInt32?, frame: Rect) -> SnapFraction {
        guard action.cycles, action == self.action, let windowID, windowID == self.windowID,
              let last = self.frame, last.isClose(to: frame, tolerance: Self.tolerance)
        else { return .half }
        return lastFraction.next
    }

    public func recording(_ action: WindowAction, windowID: UInt32?, frame: Rect, fraction: SnapFraction) -> Self {
        Self(action: action, windowID: windowID, frame: frame, lastFraction: fraction)
    }
}

/// Each window's frame before it was first snapped, and the frame it was last snapped to.
/// Bounded: the oldest window is dropped once `capacity` windows are remembered.
public struct FrameHistory: Equatable, Sendable {
    struct Entry: Equatable {
        let original: Rect
        let snapped: Rect
    }

    public static let defaultCapacity = 100

    private let entries: [UInt32: Entry]
    /// Window IDs, least recently snapped first.
    private let order: [UInt32]
    private let capacity: Int

    public init(capacity: Int = defaultCapacity) {
        self.init(entries: [:], order: [], capacity: max(1, capacity))
    }

    private init(entries: [UInt32: Entry], order: [UInt32], capacity: Int) {
        self.entries = entries
        self.order = order
        self.capacity = capacity
    }

    public var count: Int {
        entries.count
    }

    public func original(for windowID: UInt32) -> Rect? {
        entries[windowID]?.original
    }

    public func snapped(for windowID: UInt32) -> Rect? {
        entries[windowID]?.snapped
    }

    /// Records a snap from `before` to `after`. A window snapped again from where we last put it
    /// keeps its first original frame; one moved by hand in between starts afresh.
    public func recording(windowID: UInt32, before: Rect, after: Rect) -> Self {
        let previous = entries[windowID]
        let keepsOriginal = previous.map { $0.snapped.isClose(to: before, tolerance: SnapCycle.tolerance) } ?? false
        let original = keepsOriginal ? previous?.original ?? before : before
        var newOrder = order.filter { $0 != windowID } + [windowID]
        var newEntries = entries.merging([windowID: Entry(original: original, snapped: after)]) { $1 }
        while newOrder.count > capacity {
            newEntries[newOrder.removeFirst()] = nil
        }
        return Self(entries: newEntries, order: newOrder, capacity: capacity)
    }

    public func removing(windowID: UInt32) -> Self {
        Self(
            entries: entries.filter { $0.key != windowID },
            order: order.filter { $0 != windowID },
            capacity: capacity
        )
    }
}

/// Everything the window actions remember between key presses.
public struct WindowActionState: Equatable, Sendable {
    public let history: FrameHistory
    public let cycle: SnapCycle

    public static let initial = Self(history: FrameHistory(), cycle: .initial)

    public init(history: FrameHistory, cycle: SnapCycle) {
        self.history = history
        self.cycle = cycle
    }

    /// The state after `action` left `window` at `final`. Windows without an ID aren't remembered.
    public func after(_ action: WindowAction, window: FocusedWindow, fraction: SnapFraction, final: Rect) -> Self {
        guard let id = window.id else { return self }
        if action == .restore {
            return Self(history: history.removing(windowID: id), cycle: .initial)
        }
        return Self(
            history: history.recording(windowID: id, before: window.frame, after: final),
            cycle: cycle.recording(action, windowID: id, frame: final, fraction: fraction)
        )
    }
}
