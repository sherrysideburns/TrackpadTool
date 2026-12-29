import AppKit
import Combine

/// Holds the settings, saves them to
/// ~/Library/Application Support/TrackpadTool/settings.json
/// and tells the gesture engine when something changes.
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            clearCaches()
            save()
            GestureEngine.shared.reconfigure()
            if settings.enabled != oldValue.enabled {
                DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.updateStatusIcon() }
            }
            if settings.showInDock != oldValue.showInDock {
                DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.applyDockPolicy() }
            }
        }
    }

    // Worked out from the settings, kept until they change (the views ask
    // for these many times per redraw and per animation step). Main thread.
    var tileCache: [MoveRow: [Move]] = [:]
    var currentMoveCache: [MoveRow: CachedMove] = [:]
    struct CachedMove { let move: Move? }

    private func clearCaches() {
        tileCache.removeAll(keepingCapacity: true)
        currentMoveCache.removeAll(keepingCapacity: true)
    }

    let fileURL: URL
    private(set) var isFirstLaunch: Bool

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("TrackpadTool", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("settings.json")

        let data = try? Data(contentsOf: fileURL)
        var decoded: Settings?
        if let data = data {
            do {
                decoded = try JSONDecoder().decode(Settings.self, from: data)
            } catch {
                // Keep the unreadable file instead of overwriting it.
                let copy = dir.appendingPathComponent("settings.unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? data.write(to: copy)
                Log.error("Settings couldn't be read (\(error)). Started with the default setup; the old file was kept as \(copy.lastPathComponent).")
            }
        }
        if var loaded = decoded {
            let upgraded = loaded.upgrade()
            settings = loaded
            isFirstLaunch = false
            if upgraded { save() }
        } else {
            settings = .whenNothingLoaded(fileExists: FileManager.default.fileExists(atPath: fileURL.path))
            isFirstLaunch = data == nil
            save()
        }
    }

    /// Saving happens off the main thread, a moment after the last change,
    /// so dragging a slider or typing doesn't write the file every time.
    private let saveQueue = DispatchQueue(label: "TrackpadTool.settings-save", qos: .utility)
    private var pendingSave: DispatchWorkItem?

    func save() {
        pendingSave?.cancel()
        let snapshot = settings
        let url = fileURL
        let work = DispatchWorkItem { Self.write(snapshot, to: url) }
        pendingSave = work
        saveQueue.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Writes right away and waits; for quitting.
    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        let snapshot = settings
        let url = fileURL
        saveQueue.sync { Self.write(snapshot, to: url) }
    }

    private static func write(_ settings: Settings, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(settings).write(to: url, options: .atomic)
        } catch {
            Log.error("Settings couldn't be saved: \(error.localizedDescription)")
        }
    }

    // MARK: Modules

    func isOn(_ module: ModuleID) -> Bool { settings.isOn(module) }

    func setModule(_ module: ModuleID, on: Bool) {
        settings.modules[module.rawValue] = on
    }

    /// A gesture whose kind belongs to a switched-off module is ignored.
    func isAvailable(_ gesture: Gesture) -> Bool { settings.isAvailable(gesture) }

    // MARK: Bindings
    // `app` is nil for the normal setup, or an app's bundle identifier.

    /// The setting as stored: for an app, nil means "same as all apps".
    func storedConfig(for gesture: Gesture, app: String?) -> ActionConfig? {
        if let app = app { return settings.apps[app]?.bindings[gesture.key] }
        return settings.bindings[gesture.key] ?? .macDefault
    }

    func globalConfig(for gesture: Gesture) -> ActionConfig {
        settings.bindings[gesture.key] ?? .macDefault
    }

    /// The action that actually runs for a gesture in a given app.
    func effectiveConfig(for gesture: Gesture, app: String?) -> ActionConfig {
        settings.resolve(gesture, app: app)
    }

    /// Every action a gesture could run anywhere (normal setup, each app override).
    func allConfigs(for gesture: Gesture) -> [ActionConfig] {
        guard isAvailable(gesture) else { return [] }
        var list = [settings.resolve(gesture, app: nil)]
        if isOn(.perAppGestures) {
            for app in settings.apps.keys { list.append(settings.resolve(gesture, app: app)) }
        }
        return list
    }

    func isUsed(_ gesture: Gesture) -> Bool {
        allConfigs(for: gesture).contains { $0.kind != .macDefault }
    }

    /// A gesture group with its own switch (TipTap, edge swipes, force
    /// press): on means TrackpadTool handles it, off leaves it to macOS.
    func groupIsOn(_ group: GestureGroup) -> Bool {
        group.module.map(isOn) ?? true
    }

    func setGroup(_ group: GestureGroup, on: Bool) {
        guard let m = group.module else { return }
        setModule(m, on: on)
        Log.breadcrumb("Group: \(group.title) \(on ? "on" : "off")")
    }

    /// Whether a gesture group is shown: its module is on and, outside
    /// Advanced mode, it isn't an advanced group nobody uses.
    func showsGroup(_ group: GestureGroup) -> Bool {
        if let m = group.module, !isOn(m) { return false }
        if settings.advancedMode || !group.isAdvanced { return true }
        return group.gestures.contains { isUsed($0) }
    }

    func update(_ gesture: Gesture, app: String?, _ change: (inout ActionConfig) -> Void) {
        if let app = app {
            guard settings.apps[app] != nil else { return }
            var c = settings.apps[app]?.bindings[gesture.key] ?? globalConfig(for: gesture)
            change(&c)
            settings.apps[app]?.bindings[gesture.key] = c
        } else {
            var c = globalConfig(for: gesture)
            change(&c)
            settings.bindings[gesture.key] = c
        }
    }

    func clearOverride(_ gesture: Gesture, app: String) {
        settings.apps[app]?.bindings[gesture.key] = nil
    }

    // MARK: Corners

    func cornerSize(_ corner: Corner) -> CornerSize { settings.cornerSize(corner) }

    func setCornerSize(_ corner: Corner, _ size: CornerSize) {
        settings.cornerSizes[corner.rawValue] = size
    }

    /// The size all four corners share, or nil when they differ.
    var sharedCornerSize: CornerSize? {
        let sizes = Set(Corner.allCases.map { cornerSize($0) })
        return sizes.count == 1 ? sizes.first : nil
    }

    /// Sets every corner at once (one change, one save).
    func setAllCornerSizes(_ size: CornerSize) {
        var sizes = settings.cornerSizes
        for c in Corner.allCases { sizes[c.rawValue] = size }
        settings.cornerSizes = sizes
    }

    // MARK: Apps

    /// Adds an app chosen in an open panel; returns its bundle identifier.
    func addApp(at url: URL) -> String? {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
        if settings.apps[id] == nil {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            settings.apps[id] = AppProfile(name: name, path: url.path)
        }
        return id
    }

    func removeApp(_ id: String) {
        settings.apps[id] = nil
    }

    struct AppEntry: Identifiable {
        let id: String
        let profile: AppProfile
    }

    var sortedApps: [AppEntry] {
        settings.apps.map { AppEntry(id: $0.key, profile: $0.value) }
            .sorted { $0.profile.name.localizedCompare($1.profile.name) == .orderedAscending }
    }

    // MARK: Dropdown options

    struct OptionGroup: Identifiable {
        /// nil for the first group (macOS default, Do nothing).
        let category: ActionCategory?
        let actions: [ActionKind]
        var id: String { category?.rawValue ?? "basic" }
        var title: String { category?.title ?? "" }
    }

    /// Whether an action can be picked: its module is on and, outside
    /// Advanced mode, it isn't an advanced action.
    func offers(_ k: ActionKind, for gesture: Gesture? = nil) -> Bool {
        if let m = k.module, !isOn(m) { return false }
        if let g = gesture, !k.fits(g) { return false }
        if gesture == nil && k.needsGesture { return false }
        return settings.advancedMode || !k.isAdvanced
    }

    /// Defaults first, then one group per category (Windows, Snapping, …),
    /// holding the actions of switched-on modules. Outside Advanced mode,
    /// advanced actions are left out (the current one always stays, so
    /// nothing disappears).
    func optionGroups(current: ActionKind?, gesture: Gesture? = nil) -> [OptionGroup] {
        var groups = [OptionGroup(category: nil, actions: [.macDefault, .doNothing])]
        for c in ActionCategory.allCases {
            let actions = c.actions.filter { $0 == current || offers($0, for: gesture) }
            if !actions.isEmpty { groups.append(OptionGroup(category: c, actions: actions)) }
        }
        if let current = current, !groups.contains(where: { $0.actions.contains(current) }) {
            groups.append(OptionGroup(category: current.category, actions: [current]))
        }
        return groups
    }

    func resetToDefaults() {
        let apps = settings.apps
        let advanced = settings.advancedMode
        settings = .windowsStyle
        settings.apps = apps
        settings.advancedMode = advanced
    }
}
