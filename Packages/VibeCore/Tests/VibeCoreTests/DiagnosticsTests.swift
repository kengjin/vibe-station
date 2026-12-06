import Foundation
import Synchronization
import Testing
@testable import VibeCore

@Suite("Diagnostic log line")
struct DiagnosticLogLineTests {
    private let utc = TimeZone(identifier: "UTC") ?? .current

    @Test("a line has a timestamp, level, category and message")
    func formats() {
        let line = DiagnosticLogLine.format(
            date: Fixtures.fixedDate, level: .notice, category: "AppCoordinator", message: "hello", timeZone: utc
        )
        #expect(line == "2027-01-15T08:00:00.000Z [notice] [AppCoordinator] hello\n")
    }

    @Test("line breaks in a message are flattened")
    func flattens() {
        let line = DiagnosticLogLine.format(
            date: Fixtures.fixedDate, level: .error, category: "C", message: "a\nb\r\nc\rd", timeZone: utc
        )
        #expect(line.hasSuffix("a | b | c | d\n"))
        #expect(line.filter { $0 == "\n" }.count == 1)
    }

    @Test("long messages are clipped")
    func clips() {
        let message = String(repeating: "x", count: DiagnosticLogLine.maxMessageLength + 50)
        let line = DiagnosticLogLine.format(date: Fixtures.fixedDate, level: .info, category: "C", message: message)
        #expect(line.hasSuffix(String(repeating: "x", count: 10) + "…\n"))
        #expect(line.count < DiagnosticLogLine.maxMessageLength + 80)
    }
}

@Suite("Diagnostic log file")
struct DiagnosticLogFileTests {
    private let directory: URL

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiagnosticLogFileTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeLog(maxBytes: Int = 1000) -> DiagnosticLogFile {
        DiagnosticLogFile(url: directory.appendingPathComponent("Test.log"), maxBytes: maxBytes)
    }

    @Test("lines are appended in order, creating the folder")
    func appends() {
        let log = makeLog()
        log.append("one\n")
        log.append("two\n")
        #expect(log.contents() == "one\ntwo\n")
        #expect(FileManager.default.fileExists(atPath: log.url.path))
        let attributes = try? FileManager.default.attributesOfItem(atPath: log.url.path)
        #expect(attributes?[.posixPermissions] as? Int == 0o600)
    }

    @Test("a missing log reads as empty")
    func emptyWhenMissing() {
        #expect(makeLog().contents().isEmpty)
    }

    @Test("a full file is rotated, keeping one previous file")
    func rotates() throws {
        let log = makeLog(maxBytes: 10)
        log.append("aaaaaaaa\n")
        log.append("bbbbbbbb\n")
        log.append("cccccccc\n")
        log.flush()
        let previous = try String(contentsOf: log.previousURL, encoding: .utf8)
        let current = try String(contentsOf: log.url, encoding: .utf8)
        #expect(previous == "bbbbbbbb\n")
        #expect(current == "cccccccc\n")
        #expect(log.contents() == "bbbbbbbb\ncccccccc\n")
    }

    @Test("a write that fails is reported, not thrown")
    func reportsFailure() throws {
        // A file where the folder should be makes every write fail.
        try FileManager.default.createDirectory(
            at: directory.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data().write(to: directory)
        let errors = Mutex<[String]>([])
        let log = DiagnosticLogFile(url: directory.appendingPathComponent("Test.log")) { message in
            errors.withLock { $0.append(message) }
        }
        log.append("line\n")
        log.flush()
        #expect(errors.withLock { $0.count } == 1)
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("Diagnostic report")
struct DiagnosticReportTests {
    private func snapshot(tracker: DisplayTracker, granted: Bool = true) -> DiagnosticSnapshot {
        DiagnosticSnapshot(
            appVersion: "9.9.9", osVersion: "Version 26.0", hardwareModel: "Mac15,3",
            isAccessibilityGranted: granted, isAccessibilityTrusted: true,
            isAutoSaveEnabled: true, isSpacesEnabled: false, isRestoring: false, excludedAppCount: 2,
            tracker: tracker, liveDisplays: [Fixtures.builtin]
        )
    }

    private func stableTracker() throws -> DisplayTracker {
        let layout = Layout(windows: [], capturedAt: Fixtures.fixedDate)
        let office = try Fixtures.location("Office", displays: [Fixtures.builtin, Fixtures.dell]).withLayout(layout)
        let home = try Fixtures.location("Home", displays: [Fixtures.builtin])
        let initial = DisplayTracker.initial(locations: [office, home])
        return initial.handle(.settled([Fixtures.builtin, Fixtures.dell])).0
    }

    @Test("the report summarises state, displays, locations and the log")
    func renders() throws {
        let report = try DiagnosticReport.render(
            snapshot(tracker: stableTracker(), granted: false), log: "LINE\n", generatedAt: Fixtures.fixedDate
        )
        #expect(report.contains("App version: 9.9.9"))
        #expect(report.contains("Accessibility (app's view / system): no / yes"))
        #expect(report.contains("Excluded apps: 2"))
        #expect(report.contains("Display state: stable at \"Office\" (2 display(s)), unlocked, generation 0"))
        #expect(report.contains("- DELL U4025QW (external) 5120x2160 at 1440,-500"))
        #expect(report.contains("- \"Office\" (current): 2 display(s); auto-saved 0 windows from 0 apps"))
        #expect(report.contains("- \"Home\": 1 display(s); auto-saved none; saved now none"))
        #expect(report.hasSuffix("== Log ==\nLINE\n"))
    }

    @Test("empty sections say so")
    func emptySections() {
        let report = DiagnosticReport.render(
            snapshot(tracker: .initial(locations: [])), log: "", generatedAt: Fixtures.fixedDate
        )
        #expect(report.contains("== Displays the app is tracking ==\n(none)"))
        #expect(report.contains("== Saved locations ==\n(none)"))
        #expect(report.contains("== Log ==\n(empty)"))
        #expect(report.contains("Display state: starting, unlocked, generation 0"))
    }
}

@Suite("Display log descriptions")
struct DisplayLogDescriptionTests {
    @Test("every event has a description", arguments: [
        (DisplayEvent.reconfigurationBegan, "reconfiguration began"),
        (.reconfigurationEnded, "reconfiguration ended"),
        (.settled([Fixtures.builtin]), "settled on 1 display(s)"),
        (.locationsUpdated([]), "locations updated (0)"),
        (.sessionLocked, "screen locked"),
        (.sessionUnlocked, "screen unlocked"),
    ])
    func events(event: DisplayEvent, expected: String) {
        #expect(event.logDescription == expected)
    }

    @Test("the tracker describes its phase, lock and generation")
    func tracker() {
        let tracker = DisplayTracker.initial(locations: [])
        let locked = tracker.handle(.reconfigurationBegan).0.handle(.sessionLocked).0
        #expect(locked.logDescription == "reconfiguring, locked, generation 1")
        let unknown = tracker.handle(.settled([Fixtures.builtin])).0
        #expect(unknown.logDescription == "stable at an unnamed location (1 display(s)), unlocked, generation 0")
    }
}
