import Foundation

/// Turns repeated Accessibility checks into one event when the permission
/// goes off and one when it comes back, so the log line, the notification
/// and the menu bar icon happen once per change, not on every check.
struct PermissionWatch {
    enum Change: Equatable {
        /// Off at launch, or taken away while running.
        case wentOff(atLaunch: Bool)
        case cameBack
    }

    /// nil until the state at launch is known.
    private(set) var trusted: Bool?
    /// The notification bubble was shown for the current off period.
    private(set) var notified = false
    /// The first check at launch read off. Right after a start macOS can
    /// read off for one brief check, so that alone is not reported: only a
    /// second check that still reads off counts as "off at launch".
    private var offOnceAtLaunch = false

    /// Feed in the current permission; returns what changed, if anything.
    mutating func update(trusted now: Bool) -> Change? {
        if trusted == nil && !now && !offOnceAtLaunch {
            offOnceAtLaunch = true
            return nil
        }
        offOnceAtLaunch = false
        let before = trusted
        trusted = now
        switch (before, now) {
        case (nil, false): return .wentOff(atLaunch: true)
        case (true?, false): return .wentOff(atLaunch: false)
        case (false?, true):
            notified = false
            return .cameBack
        default: return nil
        }
    }

    /// True only the first time it's asked during an off period.
    mutating func shouldNotify() -> Bool {
        guard trusted == false, !notified else { return false }
        notified = true
        return true
    }

    /// The log line for a change.
    static func logLine(_ change: Change) -> String {
        switch change {
        case .wentOff(let atLaunch):
            return atLaunch
                ? "Accessibility permission is off at launch: gestures that need it do nothing"
                : "Accessibility permission was turned off: gestures that need it do nothing"
        case .cameBack:
            return "Accessibility permission allowed again: gestures work again"
        }
    }
}
