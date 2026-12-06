import Foundation

/// How important a diagnostic log line is.
public enum DiagnosticLogLevel: String, Sendable {
    case info
    case notice
    case error
}

/// Formats one log line: timestamp, level, category and a single-line message.
public enum DiagnosticLogLine {
    /// Longer messages are cut, so one runaway line can't fill the log.
    public static let maxMessageLength = 2000

    public static func format(
        date: Date,
        level: DiagnosticLogLevel,
        category: String,
        message: String,
        timeZone: TimeZone = .current
    ) -> String {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: timeZone)
        let flat = message
            .replacingOccurrences(of: "\r\n", with: " | ")
            .replacingOccurrences(of: "\n", with: " | ")
            .replacingOccurrences(of: "\r", with: " | ")
        let clipped = flat.count > maxMessageLength ? String(flat.prefix(maxMessageLength)) + "…" : flat
        return "\(date.formatted(style)) [\(level.rawValue)] [\(category)] \(clipped)\n"
    }
}

/// An append-only log file kept to a bounded size: when the file would grow past
/// `maxBytes` it becomes `<name>.1` (replacing the older one) and a new file starts.
///
/// Writes run in order on a private serial queue, so callers on any thread never block
/// on disk. `@unchecked Sendable` is safe because every stored property is immutable
/// and all file access happens on that queue.
public final class DiagnosticLogFile: @unchecked Sendable {
    public static let defaultMaxBytes = 1_000_000

    public let url: URL
    public let maxBytes: Int
    private let queue = DispatchQueue(label: "dev.vibestation.DiagnosticLogFile")
    /// Told about a failed write, e.g. to forward it to the system log. Never throws.
    private let onError: @Sendable (String) -> Void

    public init(url: URL, maxBytes: Int = defaultMaxBytes, onError: @escaping @Sendable (String) -> Void = { _ in }) {
        self.url = url
        self.maxBytes = max(maxBytes, 1)
        self.onError = onError
    }

    /// The previous file, kept after a rotation.
    public var previousURL: URL {
        url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".1")
    }

    /// Appends a line. Returns at once; the write happens on the log's queue.
    public func append(_ line: String) {
        queue.async { [self] in
            write(Data(line.utf8))
        }
    }

    /// Waits for every pending write.
    public func flush() {
        queue.sync {}
    }

    /// The previous file followed by the current one, after pending writes finish.
    /// Unreadable or missing files count as empty.
    public func contents() -> String {
        queue.sync {
            [previousURL, url]
                .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
                .joined()
        }
    }

    private func write(_ data: Data) {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try rotateIfNeeded(adding: data.count, manager: manager)
            if !manager.fileExists(atPath: url.path) {
                // Readable only by this user: it names locations and apps.
                guard manager.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600])
                else { throw CocoaError(.fileWriteUnknown) }
                return
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } catch {
            onError("Diagnostic log write failed: \(error.localizedDescription)")
        }
    }

    private func rotateIfNeeded(adding count: Int, manager: FileManager) throws {
        let size = (try? manager.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size > 0, size + count > maxBytes else { return }
        if manager.fileExists(atPath: previousURL.path) {
            try manager.removeItem(at: previousURL)
        }
        try manager.moveItem(at: url, to: previousURL)
    }
}
