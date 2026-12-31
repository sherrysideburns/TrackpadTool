import Foundation

/// The first-start practice step: which gesture to practise, when the page
/// is offered, what counts as success, and which help to show. Plain logic
/// with no windows, so it can be tested.
enum Practice {
    /// The one gesture the page asks for. All three combos use it.
    static let gesture: Gesture = .threeSwipeLeft

    /// How long the page waits for your swipe before it suggests checking
    /// macOS's own gestures.
    static let patience: TimeInterval = 8

    /// What the page says under the picture.
    enum Help: Equatable {
        /// Nothing to say yet: keep waiting for the swipe.
        case nothingYet
        case accessibilityOff
        case noTrackpad
        /// Waited `patience` seconds without a swipe.
        case checkMacOS
    }

    /// On first launch the page follows only a ready combo. "Show welcome
    /// screen again" always offers it, whatever your setup is.
    static func isOffered(firstLaunch: Bool, combo: ReadyCombo?) -> Bool {
        !firstLaunch || combo != nil
    }

    /// A swipe counts only with Accessibility allowed: without it TrackpadTool
    /// can't do its work.
    static func isSuccess(_ recognised: Gesture, accessibilityTrusted: Bool) -> Bool {
        accessibilityTrusted && recognised == gesture
    }

    /// The help to show while nothing has been practised yet. Accessibility
    /// comes first, because nothing works without it.
    static func help(accessibilityTrusted: Bool, trackpad: TrackpadWatch.State,
                     secondsWaiting: TimeInterval) -> Help {
        guard accessibilityTrusted else { return .accessibilityOff }
        if trackpad == .noTrackpad { return .noTrackpad }
        if secondsWaiting >= patience { return .checkMacOS }
        return .nothingYet
    }

    /// One plain line on what the practised swipe does in the combo.
    static func resultLine(for combo: ReadyCombo) -> String {
        let action = combo.moves[.threeSwipes].flatMap(MoveCatalog.move)?.action(for: gesture) ?? .macDefault
        return resultLine(action: action, enabled: true)
    }

    /// The same line for whatever the swipe does now. Paused (`enabled`
    /// false), it does nothing until you resume.
    static func resultLine(action: ActionKind, enabled: Bool) -> String {
        guard enabled else { return "TrackpadTool is paused. Resume it to use this swipe." }
        switch action {
        case .macDefault:
            return "From now on macOS handles this swipe."
        case .windowSwitcher:
            return "From now on this switches windows."
        case .previousTrack:
            return "From now on this goes to the previous track."
        default:
            return "From now on this does: \(action.title)."
        }
    }
}
