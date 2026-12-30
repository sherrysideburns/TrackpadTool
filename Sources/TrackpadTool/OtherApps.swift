import CoreGraphics

/// Which warnings to show about other apps that may react to the same
/// gestures or keyboard shortcuts, so two things happen at once.
enum OtherApps {
    static let rectangle = "com.knollsoft.Rectangle"
    static let betterTouchTool = "com.hegenberg.BetterTouchTool"
    static let watched: Set<String> = [rectangle, betterTouchTool]

    /// The keyboard shortcuts TrackpadTool catches with these settings
    /// (the same conditions as HotKeyCenter).
    static func workingShortcuts(_ settings: Settings) -> [Shortcut] {
        guard settings.enabled, settings.advancedMode else { return [] }
        return settings.keyShortcuts.compactMap { binding in
            guard let shortcut = binding.shortcut, binding.action.kind != .macDefault,
                  shortcut.isSafeEverywhere else { return nil }
            return shortcut
        }
    }

    /// Plain-language warnings for the watched apps that are running.
    static func warnings(running: Set<String>, gesturesOn: Bool, gestureInUse: Bool,
                         shortcuts: [Shortcut]) -> [String] {
        guard gesturesOn else { return [] }
        var lines: [String] = []
        if running.contains(rectangle) {
            let shared = Shortcut.rectangleDefaults.map(\.0).filter { standard in
                shortcuts.contains { sameKeys($0, standard) }
            }
            if !shared.isEmpty {
                let list = shared.map(\.display).joined(separator: ", ")
                lines.append("Rectangle is running and may react to the same keyboard shortcuts (\(list)), so both happen. Quit Rectangle, or switch those shortcuts off in Rectangle or on TrackpadTool’s Shortcuts page.")
            }
        }
        if running.contains(betterTouchTool) && (gestureInUse || !shortcuts.isEmpty) {
            lines.append("BetterTouchTool is running. If it reacts to the same gestures or shortcuts as TrackpadTool, both happen. Switch those off in BetterTouchTool, or quit it.")
        }
        return lines
    }

    /// Same key with the same ⌘, ⌥, ⌃ and ⇧; labels and other flags
    /// (arrow keys carry some) don't count.
    private static func sameKeys(_ a: Shortcut, _ b: Shortcut) -> Bool {
        let keys: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        return a.keyCode == b.keyCode && a.flags.intersection(keys) == b.flags.intersection(keys)
    }
}
