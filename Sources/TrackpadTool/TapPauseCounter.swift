import Foundation

/// Counts how often macOS paused the click watcher (the event tap) this
/// session, and decides when that is worth a log line: at most one a minute,
/// with the number so far.
struct TapPauseCounter {
    /// Minimum time between two log lines about pauses.
    static let logInterval: TimeInterval = 60

    /// Pauses since launch.
    private(set) var count = 0
    private var lastLogged: Date?

    /// Counts one pause. Returns the log line to write, or nil when a line
    /// was already written less than a minute ago.
    mutating func record(at now: Date = Date(), droppedHeldClick: Bool = false) -> String? {
        count += 1
        if let last = lastLogged, now.timeIntervalSince(last) < Self.logInterval { return nil }
        lastLogged = now
        return Self.logLine(count: count, droppedHeldClick: droppedHeldClick)
    }

    static func logLine(count: Int, droppedHeldClick: Bool) -> String {
        let times = count == 1 ? "1 time" : "\(count) times"
        let line = "Click watcher was paused by macOS and switched back on (\(times) this session)"
        return droppedHeldClick ? line + "; a held click was dropped" : line
    }

    /// The line for the problem report.
    static func reportLine(count: Int) -> String {
        "Click watcher paused by macOS this session: \(count == 1 ? "1 time" : "\(count) times")"
    }
}
