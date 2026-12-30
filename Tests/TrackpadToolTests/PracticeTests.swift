import AppKit
import SwiftUI
import Testing
@testable import TrackpadTool

/// The first-start practice rules. Plain logic only: no windows, no
/// trackpad, no saved settings.
@Suite struct PracticeTests {
    @Test func practisesTheThreeFingerSwipeLeft() {
        #expect(Practice.gesture == .threeSwipeLeft)
        // Every ready combo uses it for something.
        for combo in MoveCatalog.combos {
            #expect(combo.moves[.threeSwipes] != nil, "\(combo.id) has no three-finger swipes")
        }
    }

    @Test func isOfferedForAReadyComboWhenNotPaused() {
        let chill = MoveCatalog.combos[0]
        #expect(Practice.isOffered(combo: chill, enabled: true))
        #expect(!Practice.isOffered(combo: chill, enabled: false))
        #expect(!Practice.isOffered(combo: nil, enabled: true))
        #expect(!Practice.isOffered(combo: nil, enabled: false))
    }

    @Test func aSwipeCountsOnlyWithAccessibilityAndTheRightGesture() {
        #expect(Practice.isSuccess(.threeSwipeLeft, accessibilityTrusted: true))
        #expect(!Practice.isSuccess(.threeSwipeLeft, accessibilityTrusted: false))
        #expect(!Practice.isSuccess(.threeSwipeRight, accessibilityTrusted: true))
        #expect(!Practice.isSuccess(.threeClick, accessibilityTrusted: true))
    }

    @Test func helpFollowsWhatIsWrong() {
        // Accessibility off comes first, even with no trackpad.
        #expect(Practice.help(accessibilityTrusted: false, trackpad: .noTrackpad, secondsWaiting: 0) == .accessibilityOff)
        #expect(Practice.help(accessibilityTrusted: false, trackpad: .fine, secondsWaiting: 20) == .accessibilityOff)
        #expect(Practice.help(accessibilityTrusted: true, trackpad: .noTrackpad, secondsWaiting: 0) == .noTrackpad)
        #expect(Practice.help(accessibilityTrusted: true, trackpad: .fine, secondsWaiting: 0) == .nothingYet)
        #expect(Practice.help(accessibilityTrusted: true, trackpad: .fine, secondsWaiting: 7.9) == .nothingYet)
    }

    @Test func aSilentTrackpadSuggestsMacOSAfterEightSeconds() {
        #expect(Practice.patience == 8)
        #expect(Practice.help(accessibilityTrusted: true, trackpad: .fine, secondsWaiting: 8) == .checkMacOS)
        #expect(Practice.help(accessibilityTrusted: true, trackpad: .fine, secondsWaiting: 60) == .checkMacOS)
    }

    @Test func saysWhatTheSwipeDoesInEachCombo() {
        #expect(Practice.resultLine(for: MoveCatalog.combos[0]) == "From now on this switches windows.")
        #expect(Practice.resultLine(for: MoveCatalog.combos[1]) == "From now on this switches windows.")
        #expect(Practice.resultLine(for: MoveCatalog.combos[2]) == "From now on this goes to the previous track.")
    }

    @Test func aComboWithoutThatSwipeSaysMacOSHandlesIt() {
        let bare = ReadyCombo(id: "bare", name: "Bare", moves: [.threeClick: "threeClick.middle"])
        #expect(Practice.resultLine(for: bare) == "From now on macOS handles this swipe.")
    }

    // Layout runs on the main thread only.
    @MainActor @Test func practicePageIsWelcomeWidthAndFitsWithTheLongestHelp() {
        // Every help text, with and without a clash line, the longest ones included.
        let longestClashes = [ConflictChecker.dragWarning, ConflictChecker.fullScreenSwipeWarning]
        for help in [Practice.Help.nothingYet, .accessibilityOff, .noTrackpad, .checkMacOS] {
            for worked in [false, true] {
                for clashes in [[], longestClashes] {
                    let view = PracticeView(combo: MoveCatalog.combos[0], help: help, worked: worked,
                                            clashes: clashes, onFixAccessibility: {}, onOpenTrackpad: {},
                                            onDone: {})
                    let size = NSHostingView(rootView: view).fittingSize
                    #expect(size.width == 560, "width is \(size.width)")
                    #expect(size.height <= 680, "\(help) height is \(size.height)")
                }
            }
        }
    }
}
