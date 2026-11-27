import AppKit
import ApplicationServices
import os
import VibeCore

/// Opens restore sessions backed by the Accessibility API.
struct AXWindowRestorer: WindowRestoring {
    func openSession() throws(WindowReadError) -> any WindowRestoreSession {
        let entries = try AXWindowReader.readAll()
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        return AXRestoreSession(entries: entries, runningBundleIDs: Set(running))
    }
}

/// Moves windows read at open time.
///
/// `@unchecked Sendable` is safe because every stored property is immutable
/// after `init`, Accessibility calls are thread-safe for a single caller, and
/// the coordinator uses a session from one detached task at a time.
final class AXRestoreSession: WindowRestoreSession, @unchecked Sendable {
    private static let log = Logger(subsystem: "dev.vibestation.VibeStation", category: "AXRestore")
    private static let enhancedUI = "AXEnhancedUserInterface"
    /// Largest per-edge difference, in points, still counted as in place.
    private static let tolerance: Double = 2
    private static let notResponding = MoveOutcome.failed("App not responding")

    let windows: [WindowSnapshot]
    let runningBundleIDs: Set<String>
    private let elements: [AXUIElement]
    private let pids: [pid_t]
    private let appElements: [pid_t: AXUIElement]

    init(entries: [AXWindowEntry], runningBundleIDs: Set<String>) {
        windows = entries.map(\.snapshot)
        elements = entries.map(\.element)
        pids = entries.map(\.pid)
        self.runningBundleIDs = runningBundleIDs
        appElements = Dictionary(
            Set(entries.map(\.pid)).map { ($0, AXUIElementCreateApplication($0)) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    func apply(_ moves: [WindowMove]) -> [MoveOutcome] {
        var outcomes = [MoveOutcome](repeating: .failed("window gone"), count: moves.count)
        let valid = moves.indices.filter { windows.indices.contains(moves[$0].liveIndex) }
        for group in Dictionary(grouping: valid, by: { pids[moves[$0].liveIndex] }).sorted(by: { $0.key < $1.key }) {
            let restore = suspendEnhancedUI(of: appElements[group.key])
            // A hung app would cost a full Accessibility timeout per window, so after
            // its first timeout the rest of its windows are skipped for this pass.
            var isHung = false
            for offset in group.value {
                outcomes[offset] = isHung ? Self.notResponding : move(moves[offset])
                if !isHung, outcomes[offset] == Self.notResponding {
                    isHung = true
                    Self.log.notice("App not responding; skipping its other windows this pass")
                }
            }
            restore()
        }
        return outcomes
    }

    /// Turns off enhanced UI (which makes Chrome and Electron animate) and returns a closure that restores it.
    private func suspendEnhancedUI(of app: AXUIElement?) -> () -> Void {
        guard let app, app.bool(Self.enhancedUI) == true else { return {} }
        _ = app.set(Self.enhancedUI, bool: false)
        return { _ = app.set(Self.enhancedUI, bool: true) }
    }

    private func move(_ move: WindowMove) -> MoveOutcome {
        let window = elements[move.liveIndex]
        let snapshot = windows[move.liveIndex]
        if snapshot.isMinimized, move.minimize != true {
            _ = window.set(kAXMinimizedAttribute, bool: false)
        }
        if let error = setFrame(move.target, on: window) {
            Self.logFailure(error, snapshot)
            return error == .cannotComplete ? Self.notResponding : .failed("Accessibility error \(error.rawValue)")
        }
        if move.minimize == true {
            // A minimised window reports its Dock-animation frame, so don't read it back.
            let code = window.set(kAXMinimizedAttribute, bool: true)
            return code == .success ? .moved : .failed("Couldn't minimise (Accessibility error \(code.rawValue))")
        }
        return verify(window, target: move.target)
    }

    /// Sets size, position, then size again, because macOS clamps a window's size to the display it is on.
    ///
    /// Only a position error fails the move: fixed-size windows reject size changes but can still be
    /// moved, and `verify` reports a mismatch if the result is off.
    private func setFrame(_ target: Rect, on window: AXUIElement) -> AXError? {
        let size = CGSize(width: target.width, height: target.height)
        _ = window.set(kAXSizeAttribute, size: size)
        let positionCode = window.set(kAXPositionAttribute, point: CGPoint(x: target.x, y: target.y))
        _ = window.set(kAXSizeAttribute, size: size)
        return positionCode == .success ? nil : positionCode
    }

    private func verify(_ window: AXUIElement, target: Rect) -> MoveOutcome {
        guard let origin = window.point(kAXPositionAttribute), let size = window.size(kAXSizeAttribute) else {
            return .failed("Couldn't read the window back")
        }
        let actual = Rect(x: origin.x, y: origin.y, width: size.width, height: size.height)
        return Self.isClose(actual, target) ? .moved : .mismatch(actual: actual)
    }

    private static func isClose(_ lhs: Rect, _ rhs: Rect) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance
            && abs(lhs.y - rhs.y) <= tolerance
            && abs((lhs.x + lhs.width) - (rhs.x + rhs.width)) <= tolerance
            && abs((lhs.y + lhs.height) - (rhs.y + rhs.height)) <= tolerance
    }

    private static func logFailure(_ error: AXError, _ window: WindowSnapshot) {
        let app = window.appName
        log.notice("Move failed for \(app, privacy: .public) \(window.title, privacy: .private): AX \(error.rawValue)")
    }
}
