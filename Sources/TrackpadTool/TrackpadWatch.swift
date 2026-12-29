import Foundation

/// Turns repeated trackpad checks into one event when the last trackpad
/// goes missing and one when it comes back, so the log line happens once
/// per change, not on every check. Also says when this macOS version lacks
/// a function the app needs to read trackpads.
struct TrackpadWatch {
    /// What the menus show.
    enum State: Equatable {
        /// Nothing needs the trackpad (gestures paused, or none use it).
        case notNeeded
        case fine
        case noTrackpad
        case unsupported
    }

    /// What one look at the trackpads found.
    enum Reading: Equatable {
        case trackpads(Int)
        /// macOS lacks these functions.
        case unsupported(missing: [String])
    }

    enum Change: Equatable {
        /// No trackpad at launch, or the last one went away while running.
        case lost(atLaunch: Bool)
        case found(count: Int)
        case unsupported(missing: [String])
    }

    private(set) var state: State = .notNeeded
    /// nil until a trackpad check ran; kept while not needed, so a loss
    /// during a pause is not reported again on resume.
    private var missing: Bool?
    private var reportedUnsupported = false

    /// Nothing needs the trackpad right now; the last known state is kept.
    mutating func notNeeded() {
        state = .notNeeded
    }

    /// Feed in what a check found while the trackpad is needed; returns
    /// what changed, if anything.
    mutating func update(_ reading: Reading) -> Change? {
        switch reading {
        case .unsupported(let names):
            state = .unsupported
            guard !reportedUnsupported else { return nil }
            reportedUnsupported = true
            return .unsupported(missing: names)
        case .trackpads(let count) where count <= 0:
            state = .noTrackpad
            guard missing != true else { return nil }
            let atLaunch = missing == nil
            missing = true
            return .lost(atLaunch: atLaunch)
        case .trackpads(let count):
            state = .fine
            let wasMissing = missing == true
            missing = false
            return wasMissing ? .found(count: count) : nil
        }
    }

    /// The log line for a change.
    static func logLine(_ change: Change, macOS: String) -> String {
        switch change {
        case .lost(let atLaunch):
            return atLaunch
                ? "No trackpad found at launch: trackpad gestures wait until one is connected"
                : "No trackpad found: the last trackpad went away; trackpad gestures wait until it's back"
        case .found(let count):
            return "Trackpad found again: listening to \(count) trackpad(s)"
        case .unsupported(let names):
            return "This macOS version isn't supported yet (macOS \(macOS)): missing "
                + (names.isEmpty ? "MultitouchSupport" : names.joined(separator: ", "))
                + "; trackpad gestures don't work"
        }
    }

    /// The bar in the menus: a title and a line under it, or nil for none.
    static func message(_ state: State) -> (title: String, detail: String)? {
        switch state {
        case .noTrackpad:
            return ("No trackpad found", "Gestures work again when it's connected.")
        case .unsupported:
            return ("This macOS version isn't supported yet", "Gestures on the trackpad don't work.")
        case .fine, .notNeeded:
            return nil
        }
    }

    /// "26.1.0", for the log line.
    static var macOSVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}
