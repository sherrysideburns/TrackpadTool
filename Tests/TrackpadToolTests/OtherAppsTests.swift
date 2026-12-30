import CoreGraphics
import Testing
@testable import TrackpadTool

@Suite struct OtherAppsTests {
    private let both: Set<String> = [OtherApps.rectangle, OtherApps.betterTouchTool]
    private let left = Shortcut.make(123, [.maskControl, .maskAlternate])
    private let right = Shortcut.make(124, [.maskControl, .maskAlternate])
    private let own = Shortcut.make(0, [.maskCommand, .maskShift])

    private func warnings(_ running: Set<String>, gesturesOn: Bool = true, gestureInUse: Bool = true,
                          shortcuts: [Shortcut] = []) -> [String] {
        OtherApps.warnings(running: running, gesturesOn: gesturesOn,
                           gestureInUse: gestureInUse, shortcuts: shortcuts)
    }

    private func settings(_ bindings: [KeyBinding], enabled: Bool = true, advanced: Bool = true) -> Settings {
        var s = Settings.empty
        s.enabled = enabled
        s.advancedMode = advanced
        s.keyShortcuts = bindings
        return s
    }

    private func snap(_ shortcut: Shortcut?) -> KeyBinding {
        KeyBinding(shortcut: shortcut, action: ActionConfig(kind: .snapLeft))
    }

    @Test func identifiersAreExact() {
        #expect(OtherApps.rectangle == "com.knollsoft.Rectangle")
        #expect(OtherApps.betterTouchTool == "com.hegenberg.BetterTouchTool")
        let lookalikes: Set<String> = ["com.knollsoft.Hookshot", "com.knollsoft.rectangle",
                                       "com.hegenberg.BetterTouchTool.helper"]
        #expect(warnings(lookalikes, shortcuts: [left]).isEmpty)
    }

    @Test func noAppsRunningWarnsAboutNothing() {
        #expect(warnings([], shortcuts: [left]).isEmpty)
    }

    @Test func betterTouchToolWithAGestureInUse() {
        #expect(warnings([OtherApps.betterTouchTool]) == [
            "BetterTouchTool is running. If it reacts to the same gestures or shortcuts as TrackpadTool, both happen. Switch those off in BetterTouchTool, or quit it."
        ])
    }

    @Test func betterTouchToolWithOnlyAShortcut() {
        #expect(warnings([OtherApps.betterTouchTool], gestureInUse: false, shortcuts: [own]).count == 1)
    }

    @Test func rectangleListsOnlyTheSharedShortcuts() {
        #expect(warnings([OtherApps.rectangle], shortcuts: [right, own, left, left]) == [
            "Rectangle is running and may react to the same keyboard shortcuts (⌃⌥←, ⌃⌥→), so both happen. Quit Rectangle, or switch those shortcuts off in Rectangle or on TrackpadTool’s Shortcuts page."
        ])
    }

    @Test func rectangleIgnoresLabelsAndOtherFlags() {
        var recorded = left
        recorded.display = "something else"
        recorded.modifiers |= CGEventFlags([.maskSecondaryFn, .maskNumericPad]).rawValue
        #expect(warnings([OtherApps.rectangle], shortcuts: [recorded]).first?.contains("(⌃⌥←)") == true)
    }

    @Test func rectangleStaysQuietWithoutASharedShortcut() {
        // Gestures only.
        #expect(warnings([OtherApps.rectangle]).isEmpty)
        // Other keys, or the same key with one modifier more or less.
        let different = [own, Shortcut.make(123, [.maskControl, .maskAlternate, .maskShift]),
                         Shortcut.make(123, [.maskControl])]
        #expect(warnings([OtherApps.rectangle], shortcuts: different).isEmpty)
    }

    @Test func gesturesOffWarnsAboutNothing() {
        #expect(warnings(both, gesturesOn: false, shortcuts: [left]).isEmpty)
    }

    @Test func nothingSetUpWarnsAboutNothing() {
        #expect(warnings(both, gestureInUse: false).isEmpty)
    }

    @Test func bothAppsRunningAndOneQuitting() {
        let two = warnings(both, shortcuts: [left])
        #expect(two.count == 2)
        #expect(warnings([OtherApps.betterTouchTool], shortcuts: [left]) == [two[1]])
        #expect(warnings([OtherApps.rectangle], shortcuts: [left]) == [two[0]])
    }

    @Test func shortcutsWorkWithGesturesAndAdvancedModeOn() {
        #expect(OtherApps.workingShortcuts(settings([snap(left), snap(right)])) == [left, right])
    }

    @Test func shortcutsDoNotCountWithAdvancedModeOrGesturesOff() {
        #expect(OtherApps.workingShortcuts(settings([snap(left)], advanced: false)).isEmpty)
        #expect(OtherApps.workingShortcuts(settings([snap(left)], enabled: false)).isEmpty)
    }

    @Test func unfinishedOrUnsafeShortcutsDoNotCount() {
        let bindings = [
            snap(nil),
            KeyBinding(shortcut: left, action: .macDefault),
            snap(Shortcut.make(0, [.maskShift]))
        ]
        #expect(OtherApps.workingShortcuts(settings(bindings)).isEmpty)
    }

    @Test func standardWindowShortcutsAllClashWithRectangle() {
        let bindings = Shortcut.rectangleDefaults.map {
            KeyBinding(shortcut: $0.0, action: ActionConfig(kind: $0.1))
        }
        let working = OtherApps.workingShortcuts(settings(bindings))
        let line = warnings([OtherApps.rectangle], gestureInUse: false, shortcuts: working).first
        #expect(Shortcut.rectangleDefaults.allSatisfy { line?.contains($0.0.display) == true })
    }
}
