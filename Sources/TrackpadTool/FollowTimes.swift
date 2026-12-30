import Foundation

/// The ways of the window follow test: off, move the real window, or move a
/// see-through copy.
enum FollowWay: String, CaseIterable, Identifiable {
    case off, window, copy

    var id: Self { self }

    var title: String {
        switch self {
        case .off: return "Off"
        case .window: return "Move the window"
        case .copy: return "Move a see-through copy"
        }
    }
}

/// Collects how long each step of one try took and turns that into the log
/// line. A step is one update of the position.
struct FollowTimes {
    private(set) var steps = 0
    private var total: TimeInterval = 0
    private var slowest: TimeInterval = 0

    mutating func add(_ seconds: TimeInterval) {
        steps += 1
        total += seconds
        slowest = max(slowest, seconds)
    }

    /// The line for the log, or nil when nothing moved.
    func logLine(way: FollowWay, app: String) -> String? {
        guard steps > 0 else { return nil }
        let count = steps == 1 ? "1 step" : "\(steps) steps"
        return "Window follow test: \(way.title) · \(app) · \(count) · average \(Self.milliseconds(total / Double(steps))) · slowest \(Self.milliseconds(slowest))"
    }

    private static func milliseconds(_ seconds: TimeInterval) -> String {
        String(format: "%.1f ms", locale: Locale(identifier: "en_US_POSIX"), seconds * 1000)
    }
}
