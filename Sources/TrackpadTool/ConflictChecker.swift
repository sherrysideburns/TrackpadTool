import AppKit

/// Checks which trackpad gestures macOS itself is using, and whether an app
/// that may react to the same input is running, so the settings window can
/// warn when two things would happen at once.
final class ConflictChecker: ObservableObject {
    @Published private(set) var threeHoriz = false
    @Published private(set) var threeVert = false
    @Published private(set) var fourHoriz = false
    @Published private(set) var fourVert = false
    @Published private(set) var threeFingerDrag = false
    @Published private(set) var notificationCenterSwipe = false
    @Published private(set) var cornerRightClick = false
    /// Which of the apps in OtherApps.watched are running.
    @Published private(set) var runningOtherApps: Set<String> = []

    private var appsObservation: NSKeyValueObservation?

    init() {
        readRunningApps()
        // Not the launch and quit notifications: macOS doesn't send those
        // for menu bar apps.
        appsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { self?.readRunningApps() }
        }
    }

    deinit {
        appsObservation?.invalidate()
    }

    private func readRunningApps() {
        let ids = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let running = OtherApps.watched.intersection(ids)
        // Apps start and quit all the time: publish only a change in ours.
        if runningOtherApps != running { runningOtherApps = running }
    }

    /// Built-in trackpad first; the Bluetooth domain only counts when the built-in one has no value.
    private let domains = [
        "com.apple.AppleMultitouchTrackpad",
        "com.apple.driver.AppleBluetoothMultitouch.trackpad"
    ]

    func refresh() {
        readRunningApps()
        // Setting Mission Control / App Exposé to "Off" is stored in the Dock's
        // preferences, not the trackpad's, so check both.
        let verticalInUse = dockFlag("showMissionControlGestureEnabled") || dockFlag("showAppExposeGestureEnabled")
        put(\.threeHoriz, isOn("TrackpadThreeFingerHorizSwipeGesture"))
        put(\.threeVert, verticalInUse && isOn("TrackpadThreeFingerVertSwipeGesture"))
        put(\.fourHoriz, isOn("TrackpadFourFingerHorizSwipeGesture"))
        put(\.fourVert, verticalInUse && isOn("TrackpadFourFingerVertSwipeGesture"))
        put(\.threeFingerDrag, isOn("TrackpadThreeFingerDrag"))
        put(\.notificationCenterSwipe, isOn("TrackpadTwoFingerFromRightEdgeSwipeGesture"))
        put(\.cornerRightClick, isOn("TrackpadCornerSecondaryClick"))
    }

    /// Publishes only a real change: a publish redraws open pages and
    /// closes open menus.
    private func put(_ kp: ReferenceWritableKeyPath<ConflictChecker, Bool>, _ value: Bool) {
        if self[keyPath: kp] != value { self[keyPath: kp] = value }
    }

    private func isOn(_ key: String) -> Bool {
        for domain in domains {
            CFPreferencesAppSynchronize(domain as CFString)
            if let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber {
                return value.intValue != 0
            }
        }
        return false
    }

    /// A Dock gesture switch; missing means macOS's default, which is on.
    private func dockFlag(_ key: String) -> Bool {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue(key as CFString, domain) as? NSNumber)?.boolValue ?? true
    }

    static let dragWarning = "Three-finger drag is on, so three-finger swipes move windows. Turn it off in Accessibility › Pointer Control › Trackpad Options."
    static let fullScreenSwipeWarning = "macOS uses three-finger swipe left/right to switch between full-screen apps. Set it to four fingers or off."

    /// The macOS warnings for one gesture only: three-finger drag, and the
    /// three-finger swipes between full-screen apps. Same wording as issues(store:).
    func macOSIssues(for gesture: Gesture) -> [String] {
        Self.macOSLines(for: gesture, threeFingerDrag: threeFingerDrag, threeHoriz: threeHoriz)
    }

    /// Which of the macOS warnings apply to one gesture, given the two settings that are on.
    static func macOSLines(for gesture: Gesture, threeFingerDrag: Bool, threeHoriz: Bool) -> [String] {
        var lines: [String] = []
        if threeFingerDrag && [Gesture.threeSwipeUp, .threeSwipeDown, .threeSwipeLeft, .threeSwipeRight].contains(gesture) {
            lines.append(dragWarning)
        }
        if threeHoriz && [Gesture.threeSwipeLeft, .threeSwipeRight].contains(gesture) {
            lines.append(fullScreenSwipeWarning)
        }
        return lines
    }

    /// Plain-language warnings for the gestures you've changed.
    func issues(store: SettingsStore) -> [String] {
        func used(_ gestures: [Gesture]) -> Bool { gestures.contains { store.isUsed($0) } }
        var lines: [String] = []
        if threeFingerDrag && used([.threeSwipeUp, .threeSwipeDown, .threeSwipeLeft, .threeSwipeRight]) {
            lines.append(Self.dragWarning)
        }
        if threeVert && used([.threeSwipeUp, .threeSwipeDown]) {
            lines.append("macOS uses three-finger swipe up/down for Mission Control and App Exposé. Set those to four fingers or off.")
        }
        if threeHoriz && used([.threeSwipeLeft, .threeSwipeRight]) {
            lines.append(Self.fullScreenSwipeWarning)
        }
        if fourVert && used([.fourSwipeUp, .fourSwipeDown]) {
            lines.append("macOS uses four-finger swipe up/down for Mission Control and App Exposé.")
        }
        if fourHoriz && used([.fourSwipeLeft, .fourSwipeRight]) {
            lines.append("macOS uses four-finger swipe left/right to switch between full-screen apps.")
        }
        if notificationCenterSwipe && used([.edgeRight]) {
            lines.append("macOS opens Notification Center with a two-finger swipe from the right edge. Turn that off in Trackpad › More Gestures, or both will happen.")
        }
        if cornerRightClick && used([.cornerBottomLeft, .cornerBottomRight]) {
            lines.append("Your trackpad right-clicks in a bottom corner. Set Secondary click to two fingers in Trackpad › Point & Click.")
        }
        return lines
    }

    /// Warnings about running apps that may react to the same input.
    func otherAppIssues(store: SettingsStore) -> [String] {
        guard !runningOtherApps.isEmpty else { return [] }
        return OtherApps.warnings(running: runningOtherApps,
                                  gesturesOn: store.settings.enabled,
                                  gestureInUse: Gesture.allCases.contains { store.isUsed($0) },
                                  shortcuts: OtherApps.workingShortcuts(store.settings))
    }

    static func openTrackpadSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
