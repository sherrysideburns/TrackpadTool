import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

enum Pane: String, CaseIterable, Identifiable {
    case combos, gestureSettings, general
    case gestures, actions, shortcuts, modules, profiles, permissions

    var id: Self { self }

    var title: String {
        switch self {
        case .combos: return "Combos"
        case .gestures: return "Gestures"
        case .actions: return "Actions"
        case .shortcuts: return "Shortcuts"
        case .gestureSettings: return "Settings"
        case .modules: return "Modules"
        case .permissions: return "Permissions"
        case .general: return "General"
        case .profiles: return "Combo creator"
        }
    }

    var symbol: String {
        switch self {
        case .combos: return "square.grid.3x2"
        case .gestures: return "hand.point.up.left"
        case .actions: return "bolt"
        case .shortcuts: return "command"
        case .gestureSettings: return "slider.horizontal.3"
        case .modules: return "square.grid.2x2"
        case .permissions: return "lock"
        case .general: return "gearshape"
        case .profiles: return "square.stack.3d.down.right"
        }
    }
}

extension Pane {
    /// Only listed (under its own heading) in Advanced mode: the "backend"
    /// that the Combos page writes to.
    var isAdvanced: Bool {
        switch self {
        case .gestures, .actions, .shortcuts, .profiles: return true
        case .combos, .gestureSettings, .general, .modules, .permissions: return false
        }
    }
}

/// Polls the things macOS doesn't notify us about.
final class StatusWatcher: ObservableObject {
    /// One for the whole app (the dropdown and the settings window share it).
    static let shared = StatusWatcher()

    @Published var accessibilityTrusted = AX.isTrusted
    @Published var listening = GestureEngine.shared.isListening
    /// No trackpad, or this macOS can't read one (shown in the menus).
    @Published var trackpad = MultitouchReader.shared.trackpadState
    private var timer: Timer?
    /// Windows that show this status right now; the check only runs while
    /// one is open, so TrackpadTool doesn't wake the Mac for nothing.
    private var viewers = Set<String>()
    private var trackpadObserver: NSObjectProtocol?

    private init() {
        // Open menus show a lost or returned trackpad straight away.
        trackpadObserver = NotificationCenter.default.addObserver(
            forName: MultitouchReader.stateChanged, object: MultitouchReader.shared, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    func watch(_ viewer: String, _ on: Bool) {
        if on { viewers.insert(viewer) } else { viewers.remove(viewer) }
        if viewers.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            refresh()
            timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        }
    }

    /// Check now (Accessibility just changed), not at the next tick.
    func refreshNow() { refresh() }

    /// Only publishes real changes: every publish redraws every open page,
    /// and would close a menu you have open.
    private func refresh() {
        let trusted = AX.isTrusted, listening = GestureEngine.shared.isListening
        if accessibilityTrusted != trusted { accessibilityTrusted = trusted }
        if self.listening != listening { self.listening = listening }
        let trackpad = MultitouchReader.shared.trackpadState
        if self.trackpad != trackpad { self.trackpad = trackpad }
    }

    deinit {
        timer?.invalidate()
        if let o = trackpadObserver { NotificationCenter.default.removeObserver(o) }
    }
}

/// Which settings page is showing, and which app the Gestures page edits.
/// (A class instead of @State, because the @State macro needs full Xcode
/// and this builds with the Command Line Tools.)
final class NavigationModel: ObservableObject {
    static let shared = NavigationModel()
    @Published var pane: Pane? = .combos {
        didSet {
            // Gestures is part of Combos now: links to it land there.
            if pane == .gestures { pane = .combos; return }
            if pane != oldValue { Log.breadcrumb("Settings page: \(pane?.title ?? "none")") }
        }
    }
    /// Bundle identifier of the app being edited; nil = all apps.
    @Published var app: String?
}

struct SettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var status = StatusWatcher.shared
    @ObservedObject private var nav = NavigationModel.shared

    /// Permissions are part of General.
    /// Settings and Permissions live on the General page (Modules is gone).
    /// Settings and Permissions live on General; Gestures is part of Combos.
    private func listed(_ p: Pane) -> Bool {
        p != .permissions && p != .gestureSettings && p != .modules && p != .gestures
    }

    /// The page to show: an Advanced page falls back to Combos when Advanced
    /// mode is off (a combo file being opened still shows its page).
    private var shownPane: Pane {
        let p = nav.pane ?? .combos
        if p.isAdvanced && p != .profiles && !store.settings.advancedMode { return .combos }
        return p
    }

    private var mainPanes: [Pane] {
        // Combo files stay listed while a file being opened shows there.
        Pane.allCases.filter { (!$0.isAdvanced || (!store.settings.advancedMode && $0 == .profiles && nav.pane == .profiles)) && listed($0) }
    }

    private var advancedPanes: [Pane] {
        Pane.allCases.filter { $0.isAdvanced && listed($0) }
    }

    var body: some View {
        NavigationSplitView {
            GlassSidebar(nav: nav, main: mainPanes, advanced: store.settings.advancedMode ? advancedPanes : [],
                         selected: shownPane)
            .navigationSplitViewColumnWidth(190)
        } detail: {
            // Only the page you're on is built (memory first).
            switch shownPane {
            case .combos, .gestures: CombosPane(status: status, nav: nav)
            case .general, .permissions, .gestureSettings, .modules: GeneralPane(status: status, nav: nav)
            case .actions: ActionsPane(nav: nav)
            case .shortcuts: ShortcutsPane()
            case .profiles: ComboCreatorPane()
            }
        }
        .frame(minWidth: 820, minHeight: 640)
        .onChange(of: store.settings.advancedMode) { advanced in
            // Leaving Advanced mode: don't stay on a page the sidebar no longer lists.
            if !advanced, let p = nav.pane, p.isAdvanced, p != .profiles { nav.pane = .combos }
        }
    }
}

/// Which sidebar bubble is breathing after a click.
private final class SidebarPulse: ObservableObject {
    static let shared = SidebarPulse()
    @Published var pane: Pane?
}

/// The sidebar: the page you're on sits in a Liquid Glass bubble that
/// glides to the page you click and breathes once (grows, then settles
/// with a small bounce). Its icon and name sit on top of the glass.
private struct GlassSidebar: View {
    @ObservedObject var nav: NavigationModel
    @ObservedObject private var pulse = SidebarPulse.shared
    let main: [Pane]
    let advanced: [Pane]
    let selected: Pane
    @Namespace private var bubble

    init(nav: NavigationModel, main: [Pane], advanced: [Pane], selected: Pane) {
        self.nav = nav
        self.main = main
        self.advanced = advanced
        self.selected = selected
    }

    var body: some View {
        ScrollView {
            GlassGroup(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(main) { item($0) }
                    if !advanced.isEmpty {
                        Text("Advanced")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 12)
                            .padding(.top, 14)
                            .padding(.bottom, 2)
                        ForEach(advanced) { item($0) }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder
    private func item(_ p: Pane) -> some View {
        let on = p == selected
        let label = Label {
            Text(p.title).font(.system(size: 13, weight: on ? .semibold : .regular))
        } icon: {
            Image(systemName: p.symbol)
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
                .frame(width: 20)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Capsule())

        Button { pick(p) } label: {
            if on {
                // The glass on the item itself: its text is drawn on the glass.
                label
                    .glassSurface(.regular, tint: Color.accentColor.opacity(0.12), interactive: true, in: Capsule())
                    .glassMorph("sidebar.bubble", in: bubble)
            } else {
                label
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(pulse.pane == p ? 1.07 : 1)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func pick(_ p: Pane) {
        let switching = nav.pane != p
        if switching {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { nav.pane = p }
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Breathe once the new page is on screen: building a big page (Combos)
        // takes a moment, and a breath started before it was swallowed by it.
        DispatchQueue.main.asyncAfter(deadline: .now() + (switching ? 0.05 : 0)) {
            let pulse = SidebarPulse.shared
            // Grow quickly, then settle back with a small bounce.
            withAnimation(.spring(response: 0.16, dampingFraction: 0.7)) { pulse.pane = p }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.45)) {
                    if pulse.pane == p { pulse.pane = nil }
                }
            }
        }
    }
}

struct PaneHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 22, weight: .semibold))
            Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.top, 22)
    }
}

// MARK: - Gestures

/// Which gestures have their action's settings unfolded (the gear).
final class ActionSettingsOpen: ObservableObject {
    static let shared = ActionSettingsOpen()
    @Published var gestures: Set<String> = []
}

struct GestureRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var open = ActionSettingsOpen.shared
    let gesture: Gesture
    /// nil = editing "all apps".
    let app: String?
    /// Compact, like the menu bar's list: a blue icon, the name and a small
    /// action menu, without the explanation line (on the Combos page).
    var compact = false

    var body: some View {
        let stored = store.storedConfig(for: gesture, app: app)
        let global = store.globalConfig(for: gesture)
        let editable: ActionConfig? = app == nil ? global : stored
        let shown = stored ?? global
        VStack(alignment: .leading, spacing: 8) {
            if compact {
                HStack(spacing: 8) {
                    Image(systemName: gesture.symbol)
                        .font(.system(size: 12))
                        .foregroundStyle(shown.kind == .macDefault ? Color.secondary : Color.accentColor)
                        .frame(width: 18)
                    Text(gesture.title).font(.system(size: 12.5))
                    Spacer(minLength: 6)
                    if let kind = editable?.kind, kind.hasOptions { gear(kind) }
                    ActionMenu(gesture: gesture,
                               current: app != nil && stored == nil ? nil : shown.kind,
                               inheritTitle: app == nil ? nil : "\(inheritName) (\(global.kind.title))",
                               onSelect: select)
                        .controlSize(.small)
                }
            } else {
            LabeledContent {
                HStack(spacing: 6) {
                    if let kind = editable?.kind, kind.hasOptions { gear(kind) }
                    ActionMenu(gesture: gesture,
                               current: app != nil && stored == nil ? nil : (stored ?? global).kind,
                               inheritTitle: app == nil ? nil : "\(inheritName) (\(global.kind.title))",
                               onSelect: select)
                }
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(gesture.title)
                        Text(app != nil && stored == nil ? "Follows your all-apps setup" : subtitle(stored ?? global))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: gesture.symbol)
                }
            }
            }

            if editable?.kind == .keyboardShortcut {
                HStack {
                    Text("Shortcut").foregroundStyle(.secondary)
                    Spacer()
                    ShortcutRecorderButton(shortcut: shortcutBinding)
                }
                .padding(.leading, 28)
            }
            if editable?.kind == .openApp {
                HStack {
                    Text("App").foregroundStyle(.secondary)
                    Spacer()
                    Button(appName(editable) ?? "Choose app…") { chooseApp() }
                }
                .padding(.leading, 28)
            }
            // The action's own settings (like minimizing the window under
            // the pointer, or a slider's speed): folded away behind the gear.
            if let kind = editable?.kind, kind.hasOptions, open.gestures.contains(gesture.key) {
                ActionOptions(kind: kind)
                    .padding(.leading, 28)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// Shows or hides the action's settings.
    private func gear(_ kind: ActionKind) -> some View {
        let shown = open.gestures.contains(gesture.key)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                if shown { open.gestures.remove(gesture.key) } else { open.gestures.insert(gesture.key) }
            }
        } label: {
            Image(systemName: shown ? "gearshape.fill" : "gearshape")
                .font(.system(size: compact ? 12 : 13))
                .foregroundStyle(shown ? Color.accentColor : Color.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(shown ? "Hide the settings of \(kind.title)" : "Settings of \(kind.title)")
        .accessibilityLabel(shown ? "Hide settings" : "Show settings")
    }

    private var inheritName: String {
        "Same as all apps"
    }

    private func select(_ kind: ActionKind?) {
        if let kind = kind {
            store.update(gesture, app: app) { $0.kind = kind }
        } else if let app = app {
            store.clearOverride(gesture, app: app)
        }
    }

    private var shortcutBinding: Binding<Shortcut?> {
        Binding(
            get: { store.storedConfig(for: gesture, app: app)?.shortcut },
            set: { newValue in store.update(gesture, app: app) { $0.shortcut = newValue } }
        )
    }

    private func appName(_ config: ActionConfig?) -> String? {
        guard let path = config?.appPath else { return nil }
        return FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.update(gesture, app: app) { $0.appPath = url.path }
        }
    }

    private func subtitle(_ config: ActionConfig) -> String {
        let isClick = gesture.isPressLike
        switch config.kind {
        case .macDefault:
            if gesture.isCornerForce { return "Same as Force press" }
            return gesture == .forcePress ? "Look Up, as usual" : "Not changed"
        case .doNothing: return gesture.isClick ? "Click is blocked" : "Ignored"
        case .hideAllApps: return "Like ⌘H in every app at once"
        case .restoreHiddenApps: return "Brings back what was hidden"
        case .windowSwitcher: return isClick ? "Jumps to your previous app" : "Like ⌘Tab: hold to browse, lift to switch"
        case .minimizeAllWindows: return "Every window goes into the Dock"
        case .minimizeWindow:
            return store.settings.minimizeUnderPointer ? "Sends the window under the pointer to the Dock" : "Sends the front window to the Dock"
        case .restoreAllMinimized: return "Every minimized window comes back"
        case .volumeSlider: return gesture.isVerticalSlide ? "Keep your fingers down and slide" : "Only slides on an up or down swipe"
        case .restoreMinimizedWindow: return "Brings back the last window you minimized"
        case .toggleMaximizeWindow: return "Fills the screen; do it again to restore"
        case .maximizeAllWindows: return "Every open window fills its screen"
        case .snapLeft, .snapRight, .snapTop, .snapBottom, .snapTopLeft, .snapTopRight, .snapBottomLeft, .snapBottomRight,
             .snapLeftThird, .snapCenterThird, .snapRightThird, .snapLeftTwoThirds, .snapRightTwoThirds:
            return "Snaps the front window"
        case .maximizeWindow: return "Front window fills the screen"
        case .centerWindow: return "Moves the front window to the middle"
        case .restoreWindowSize: return "Puts a snapped window back as it was"
        case .moveToNextDisplay: return "Sends the front window to your other display"
        case .nextTab: return "Presses ⌘⇧]"
        case .previousTab: return "Presses ⌘⇧["
        case .newTab: return "Presses ⌘T"
        case .closeTab: return "Presses ⌘W"
        case .reopenTab: return "Presses ⌘⇧T"
        case .keyboardShortcut: return config.shortcut.map { "Presses \($0.display)" } ?? "No shortcut recorded yet"
        case .openApp: return appName(config).map { "Opens \($0)" } ?? "No app chosen yet"
        case .forceQuit: return "Same as ⌘⌥⎋"
        case .middleClick: return "Clicks the middle mouse button"
        case .copy: return "Presses ⌘C"
        case .paste: return "Presses ⌘V"
        case .cut: return "Presses ⌘X"
        case .undo: return "Presses ⌘Z"
        case .redo: return "Presses ⇧⌘Z"
        case .pasteWithoutFormatting: return "Presses ⌥⇧⌘V"
        case .selectAll: return "Presses ⌘A"
        case .find: return "Presses ⌘F"
        case .findNext: return "Presses ⌘G"
        case .save: return "Presses ⌘S"
        case .newDocument: return "Presses ⌘N"
        case .deleteWord: return "Presses ⌥⌫"
        case .lineStart: return "Presses ⌘←"
        case .lineEnd: return "Presses ⌘→"
        case .documentStart: return "Presses ⌘↑"
        case .documentEnd: return "Presses ⌘↓"
        case .emojiPicker: return "Presses ⌃⌘Space"
        case .screenshotArea: return "Your screenshot shortcut (⇧⌘4)"
        case .playPause: return "Like the ⏯ key"
        case .nextTrack: return "Like the ⏭ key"
        case .previousTrack: return "Like the ⏮ key"
        case .volumeUp, .volumeDown, .mute: return "Like your keyboard's volume keys"
        case .screenshotScreen: return "Your screenshot shortcut (⇧⌘3)"
        case .screenshotWindow: return "Click a window to capture it"
        case .screenshotAreaToClipboard: return "Your shortcut for it (⌃⇧⌘4)"
        case .screenshotScreenToClipboard: return "Your shortcut for it (⌃⇧⌘3)"
        case .screenshotToolbar: return "Your shortcut for it (⇧⌘5)"
        case .missionControl: return "Every window and your Spaces"
        case .appExpose: return "Only the front app's windows"
        case .showDesktop: return "Windows aside; again to bring back"
        case .launchpad: return "Start an app"
        case .previousSpace: return "Your shortcut for it (⌃←)"
        case .nextSpace: return "Your shortcut for it (⌃→)"
        case .spotlight: return "Your Spotlight shortcut (⌘Space)"
        case .lockScreen: return "Presses ⌃⌘Q"
        }
    }
}

// MARK: - Permissions

/// Permissions, shown on the General page.
struct PermissionsSections: View {
    @ObservedObject var status: StatusWatcher

    var body: some View {
        Section {
            HStack {
                Label("Accessibility", systemImage: "accessibility")
                Spacer()
                if status.accessibilityTrusted {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Label("Not allowed yet", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                }
            }
            HStack {
                Label("Reading the trackpad", systemImage: "hand.point.up.left")
                Spacer()
                Text(status.listening ? "Active" : "Idle").foregroundStyle(.secondary)
            }
            HStack {
                Button("Ask for access") { AX.requestTrust() }
                Button("Open Accessibility settings") { ConflictChecker.openAccessibilitySettings() }
            }
        } header: {
            Text("Permissions")
        } footer: {
            Text("Accessibility is needed to switch and snap windows, send shortcuts, and catch clicks and force presses. The trackpad is only read while a gesture is set. If gestures stop working after an update, remove TrackpadTool from the Accessibility list and add it again.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - General

final class LoginItemModel: ObservableObject {
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled
    @Published var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "Couldn’t change this: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct GeneralPane: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var status: StatusWatcher
    @ObservedObject private var follow = FollowTest.shared
    @ObservedObject var nav: NavigationModel
    @ObservedObject private var updates = UpdateChecker.shared
    @StateObject private var login = LoginItemModel()
    @StateObject private var conflicts = ConflictChecker()
    @ObservedObject private var hotKeys = HotKeyCenter.shared

    private var snapSpotsSection: some View {
        Section {
            Toggle(isOn: $store.settings.showSnapSpots) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show snap spots")
                    Text("Point at a window and hold the key to see where it can go, on every display.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Key to hold") {
                ShortcutRecorderButton(shortcut: Binding(
                    get: { store.settings.snapSpotsKey },
                    set: { if let key = $0 { store.settings.snapSpotsKey = key } }
                ))
            }
            if !store.settings.snapSpotsKey.isSafeEverywhere {
                Label("Add ⌘, ⌥ or ⌃ (or use an F-key): a plain key would stop you typing it", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if hotKeys.snapSpotsTaken {
                Label("Already used by another app or one of your shortcuts", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Snap spots")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(title: "General", subtitle: "App behavior, trackpad settings, permissions and help.")
            Form {
                Section {
                    Toggle("Gestures on", isOn: $store.settings.enabled)
                    Toggle(isOn: $store.settings.advancedMode) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Advanced mode")
                            Text("Adds pages to set every gesture, action and shortcut yourself, per app too, and to import or export combo files. Your combo keeps working either way.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Also show icon in Dock", isOn: $store.settings.showInDock)
                    Toggle("Open at login", isOn: Binding(
                        get: { login.openAtLogin },
                        set: { login.set($0) }
                    ))
                    if let error = login.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    Toggle(isOn: $store.settings.showCalibrateInMenu) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show calibrate button in menu")
                            Text("The force press calibration button in the menu under the menu bar icon.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                snapSpotsSection
                GestureSettingsSections(nav: nav, conflicts: conflicts)
                PermissionsSections(status: status)
                Section {
                    Button("Restore the default setup") { store.resetToDefaults() }
                    Button("Show settings file in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
                    }
                }
                Section {
                    if Log.previousSessionEndedUnexpectedly {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text("TrackpadTool stopped unexpectedly last time (a crash, a freeze or Force Quit). The log has the details.")
                                .font(.callout)
                            Spacer()
                            Button("Report…") { (NSApp.delegate as? AppDelegate)?.showReport() }
                        }
                    }
                    HStack {
                        Button("Open log") {
                            Log.flush()
                            NSWorkspace.shared.open(Log.fileURL, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
                        }
                        Button("Show in Finder") {
                            Log.flush()
                            NSWorkspace.shared.activateFileViewerSelecting([Log.fileURL])
                        }
                        Button("Copy log") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Log.tail(lines: 400), forType: .string)
                            GlassHUD.shared.show(symbol: "doc.on.doc", text: "Last 400 log lines copied")
                        }
                        Button("Clear log") { Log.clear() }
                    }
                } header: {
                    Text("Error log")
                } footer: {
                    Text("Kept in ~/Library/Logs/TrackpadTool. It records errors, crashes, freezes and what TrackpadTool was doing just before, so a problem can be traced. It stays on your Mac unless you share it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if follow.revealed {
                    Section {
                        Picker("Way", selection: $follow.way) {
                            ForEach(FollowWay.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.radioGroup)
                    } header: {
                        Text("Window follow test")
                    } footer: {
                        Text("Click another app’s window, then hold ⌃⌥ and slide one finger on the trackpad without clicking.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    // ⌥-click shows the hidden window follow test.
                    LabeledContent("Version", value: AppInfo.version)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if NSEvent.modifierFlags.contains(.option) { follow.reveal() }
                        }
                    LabeledContent("Developer", value: "SherrySideBurns")
                    UpdateRows(updates: updates)
                    LabeledContent("Source code and updates") {
                        Link("GitHub", destination: AppInfo.website)
                    }
                    Button("Report a problem…") { (NSApp.delegate as? AppDelegate)?.showReport() }
                    Button("Show welcome screen again") { (NSApp.delegate as? AppDelegate)?.showWelcome() }
                    Button("Quit TrackpadTool") { NSApp.terminate(nil) }
                } header: {
                    Text("About")
                }
            }
            .formStyle(.grouped)
        }
        .onAppear {
            conflicts.refresh()
            updates.clearStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            conflicts.refresh()
        }
    }
}

/// The daily update check: its switch and the "Check now" button.
struct UpdateRows: View {
    @ObservedObject var updates: UpdateChecker

    var body: some View {
        Toggle(isOn: $updates.daily) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Check for a new version once a day")
                Text("Asks GitHub for the newest release. Nothing about you or your Mac is added.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        HStack {
            Button("Check now") { updates.checkNow() }
            if let text = updates.status.text {
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Gesture settings

/// The fine-tuning that used to sit between the gestures: corner sizes,
/// force press strength and calibration, and clashes with macOS gestures.
struct GestureSettingsSections: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var nav: NavigationModel
    @ObservedObject var conflicts: ConflictChecker

    var body: some View {
                Section {
                    CornerSettingsRow()
                } header: {
                    Text("Trackpad settings · Corners")
                } footer: {
                    Text("How much of each trackpad corner counts as a corner click\(cornerForceUsed ? " or a corner force press" : ""). Off always clicks normally\(cornerForceUsed ? ", and a force press there does what Force press does" : "").")
                        .font(.caption).foregroundStyle(.secondary)
                }

                // Force press is an Advanced feature; its settings show when it's in use.
                if store.settings.advancedMode || store.showsGroup(.forcePress) {
                    Section {
                        if store.isOn(.forcePress) {
                            HStack {
                                Picker("Force needed", selection: $store.settings.forceStrength) {
                                    ForEach(ForceStrength.allCases.filter { $0 != .matchMac || store.settings.forceCalibration != nil }) { s in
                                        Text(s.title).tag(s)
                                    }
                                }
                                .pickerStyle(.segmented)
                                Button("Calibrate…") { (NSApp.delegate as? AppDelegate)?.showCalibration() }
                            }
                        } else {
                            moduleOff(.forcePress)
                        }
                    } header: {
                        Text("Force press")
                    } footer: {
                        Text("Calibrate once (force click a pad three times) so the action happens together with your Mac’s force-click buzz: that’s “Match macOS”. Light, Medium and Firm instead use how much harder than a normal click you press. Set “Look up & data detectors” to “Tap with three fingers” or Off in Trackpad settings, or Look Up may pop up as well.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section {
                    let issues = conflicts.issues(store: store)
                    if issues.isEmpty {
                        Label("No clashes: macOS doesn’t use any gesture you’ve set.", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(issues, id: \.self) { issue in
                            Label(issue, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Open Trackpad settings") { ConflictChecker.openTrackpadSettings() }
                    }
                } header: {
                    Text("Clashes with macOS")
                } footer: {
                    Text("When macOS uses the same gesture, both react. Switch it off in Trackpad settings to leave it to TrackpadTool.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                let otherApps = conflicts.otherAppIssues(store: store)
                if !otherApps.isEmpty {
                    Section {
                        ForEach(otherApps, id: \.self) { issue in
                            Label(issue, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                        }
                    } header: {
                        Text("Clashes with other apps")
                    }
                }
    }

    /// A corner has its own force press action (corner sizes apply to it too).
    private var cornerForceUsed: Bool {
        store.isOn(.forcePress) && Gesture.allCases.contains { $0.isCornerForce && store.isUsed($0) }
    }

    private func moduleOff(_ module: ModuleID) -> some View {
        HStack {
            Text("The \(module.title) module is off.").foregroundStyle(.secondary)
            Spacer()
            Button("Turn on") { store.setModule(module, on: true) }
        }
    }
}

/// Whether an app is installed on this Mac, by bundle identifier. Cached
/// for a minute, since views ask on every redraw.
enum AppPresence {
    private static var cache: [String: (installed: Bool, at: Date)] = [:]

    static func isInstalled(_ bundleID: String) -> Bool {
        if let hit = cache[bundleID], Date().timeIntervalSince(hit.at) < 60 { return hit.installed }
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
        cache[bundleID] = (installed, Date())
        return installed
    }
}
