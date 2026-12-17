import AppKit
import UniformTypeIdentifiers

// MARK: - The .tpt file

/// A TrackpadTool profile, as stored in a .tpt file (plain JSON).
/// It only ever holds data: gestures, modules and per-app overrides.
/// Never code, never file paths.
struct ProfileFile: Codable, Equatable {
    static let formatName = "TrackpadTool profile"
    /// 2 (0.7): files say which parts they hold (`parts`).
    static let currentFormat = 2

    var format: String = ProfileFile.formatName
    var formatVersion: Int = ProfileFile.currentFormat
    var name: String
    var note: String?
    var createdWith: String?
    var created: Date?
    var modules: [String: Bool] = [:]
    var bindings: [String: ActionConfig] = [:]
    var apps: [String: AppProfile] = [:]
    // Added in 0.6; older files simply don't have them.
    var cornerSizes: [String: CornerSize]?
    // Added in 0.7: the parts this combo holds; nil = a complete setup.
    var parts: [String]?
    // Added in 0.9: keyboard shortcuts.
    var keyShortcuts: [KeyBinding]?
}

extension UTType {
    static var trackpadToolProfile: UTType {
        UTType(filenameExtension: "tpt") ?? .json
    }
}

/// Why a file was refused.
struct ProfileError: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

enum ProfileValidator {
    static let maxFileSize = 256 * 1024
    static let maxApps = 50

    /// Reads and checks a .tpt file. Anything unexpected → refused, nothing changes.
    static func load(_ url: URL) throws -> ProfileFile {
        // Read at most one byte past the limit, whatever the file says its
        // size is (a link to something huge can't make us read it all).
        // Only ordinary files (a pipe or device would make the read wait forever).
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            throw ProfileError(reason: "The file can't be read.")
        }
        let data: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            data = try handle.read(upToCount: maxFileSize + 1) ?? Data()
        } catch {
            throw ProfileError(reason: "The file can't be read.")
        }
        guard !data.isEmpty else { throw ProfileError(reason: "The file is empty.") }
        guard data.count <= maxFileSize else { throw ProfileError(reason: "The file is too large to be a TrackpadTool combo.") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file: ProfileFile
        do {
            file = try decoder.decode(ProfileFile.self, from: withoutStageManager(data))
        } catch {
            throw ProfileError(reason: "This isn't a valid TrackpadTool profile, or it contains an action this version doesn't know.")
        }
        try validate(file)
        return sanitized(file)
    }

    /// Combo files from before 0.3 can hold Stage Manager parts and actions,
    /// which TrackpadTool no longer has: they're left out, the rest imports.
    static func withoutStageManager(_ data: Data) -> Data {
        let removed: Set<String> = ["stageSwitcher", "previousStage", "toggleStageManager", "toggleStageStrip"]
        guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return data }
        func keep(_ config: Any?) -> Bool {
            guard let kind = (config as? [String: Any])?["kind"] as? String else { return true }
            return !removed.contains(kind)
        }
        func cleanBindings(_ value: Any?) -> Any? {
            guard let dict = value as? [String: Any] else { return value }
            return dict.filter { keep($0.value) }
        }
        root["stageSetOn"] = nil
        root["stageBindings"] = nil
        if var modules = root["modules"] as? [String: Any] {
            modules["stageManager"] = nil
            root["modules"] = modules
        }
        if let parts = root["parts"] as? [Any] {
            root["parts"] = parts.filter { ($0 as? String) != "stageManager" }
        }
        if let bindings = root["bindings"] { root["bindings"] = cleanBindings(bindings) }
        if let apps = root["apps"] as? [String: Any] {
            root["apps"] = apps.mapValues { app -> Any in
                guard var a = app as? [String: Any] else { return app }
                if let b = a["bindings"] { a["bindings"] = cleanBindings(b) }
                return a
            }
        }
        if let keys = root["keyShortcuts"] as? [Any] {
            root["keyShortcuts"] = keys.filter { keep(($0 as? [String: Any])?["action"]) }
        }
        return (try? JSONSerialization.data(withJSONObject: root)) ?? data
    }

    static func validate(_ f: ProfileFile) throws {
        func fail(_ s: String) throws -> Never { throw ProfileError(reason: s) }
        if f.format != ProfileFile.formatName { try fail("This isn't a TrackpadTool profile.") }
        if f.formatVersion > ProfileFile.currentFormat {
            try fail("This profile was made by a newer TrackpadTool. Update TrackpadTool first.")
        }
        if f.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || f.name.count > 80 { try fail("The combo's name is missing or too long.") }
        if (f.note?.count ?? 0) > 500 { try fail("The combo's description is too long.") }
        if (f.createdWith?.count ?? 0) > 40 { try fail("The combo's version label is too long.") }
        for text in [f.name, f.note ?? "", f.createdWith ?? ""] + f.apps.values.map(\.name) where hasHiddenCharacters(text) {
            try fail("The combo contains hidden or text-direction characters, which could make it look like something else.")
        }
        let moduleKeys = Set(ModuleID.allCases.map(\.rawValue))
        if let bad = f.modules.keys.first(where: { !moduleKeys.contains($0) }) { try fail("Unknown module “\(bad.prefix(40))”.") }
        try checkBindings(f.bindings)
        let partKeys = Set(ComboPart.allCases.map(\.rawValue))
        if let bad = f.parts?.first(where: { !partKeys.contains($0) }) {
            try fail("Unknown combo part “\(bad.prefix(40))”.")
        }
        let cornerKeys = Set(Corner.allCases.map(\.rawValue))
        if let bad = f.cornerSizes?.keys.first(where: { !cornerKeys.contains($0) }) {
            try fail("Unknown trackpad corner “\(bad.prefix(40))”.")
        }
        if f.apps.count > maxApps { try fail("Too many app-specific setups (over \(maxApps)).") }
        let keys = f.keyShortcuts ?? []
        if keys.count > 100 { try fail("Too many keyboard shortcuts (over 100).") }
        let allowedFlags: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn]
        for k in keys {
            if let s = k.shortcut, s.keyCode > 127 || s.modifiers & ~allowedFlags.rawValue != 0 {
                try fail("A keyboard shortcut in this combo isn't valid.")
            }
            if [.keyboardShortcut, .openApp, .middleClick].contains(k.action.kind) {
                try fail("A keyboard shortcut in this combo runs an action shortcuts can't use.")
            }
            if let s = k.shortcut, !s.isSafeEverywhere {
                try fail("A keyboard shortcut in this combo has no ⌘, ⌥ or ⌃ and would block normal typing.")
            }
        }
        for (id, app) in f.apps {
            if !isBundleID(id) { try fail("“\(id.prefix(40))” isn't a valid app identifier.") }
            if app.name.isEmpty || app.name.count > 80 { try fail("An app name is missing or too long.") }
            try checkBindings(app.bindings)
        }
    }

    private static func checkBindings(_ bindings: [String: ActionConfig]) throws {
        let gestureKeys = Set(Gesture.allCases.map(\.rawValue))
        let allowedFlags: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn]
        for (key, config) in bindings {
            if !gestureKeys.contains(key) { throw ProfileError(reason: "Unknown gesture “\(key.prefix(40))”.") }
            if let s = config.shortcut {
                if s.keyCode > 127 || s.modifiers & ~allowedFlags.rawValue != 0 || s.display.count > 24 {
                    throw ProfileError(reason: "A keyboard shortcut in this profile isn't valid.")
                }
            }
            if let id = config.appID, !isBundleID(id) {
                throw ProfileError(reason: "An “Open app” action points to an invalid app identifier.")
            }
        }
    }

    /// Control characters (other than line breaks in notes) and characters
    /// that flip text direction, which can disguise what text says.
    static func hasHiddenCharacters(_ s: String) -> Bool {
        let hidden: Set<UInt32> = [0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E,
                                   0x2060, 0x2066, 0x2067, 0x2068, 0x2069, 0xFEFF]
        return s.unicodeScalars.contains { u in
            if u == "\n" { return false }
            return CharacterSet.controlCharacters.contains(u) || hidden.contains(u.value)
                || (0xE0000...0xE007F).contains(u.value)   // invisible tag characters
        }
    }

    static func isBundleID(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z0-9][A-Za-z0-9.\\-]{0,154}$", options: .regularExpression) != nil
    }

    /// Drops anything we never trust from a file: file paths.
    /// Also rebuilds every shortcut's label from its keys, so what the
    /// review screen shows is what will actually be pressed.
    private static func sanitized(_ f: ProfileFile) -> ProfileFile {
        func clean(_ config: ActionConfig) -> ActionConfig {
            var c = config
            c.appPath = nil
            if var s = c.shortcut {
                s.display = Shortcut.label(keyCode: s.keyCode, modifiers: s.modifiers)
                c.shortcut = s
            }
            return c
        }
        var f = f
        f.keyShortcuts = f.keyShortcuts?.map { k in
            var k = k
            k.id = UUID()   // ids from a file could repeat
            k.action = clean(k.action)
            if let s = k.shortcut { k.shortcut = Shortcut.make(s.keyCode, s.flags) }
            return k
        }
        f.bindings = f.bindings.mapValues(clean)
        f.apps = f.apps.mapValues { app in
            var a = app
            a.path = nil
            a.bindings = app.bindings.mapValues(clean)
            return a
        }
        return f
    }
}

// MARK: - Combo files of earlier versions

/// A .tpt file saved or imported by an earlier version (Combo files). Read
/// once, when they become tiles of your own (moveOldComboFiles).
struct SavedTemplate: Identifiable {
    var id: URL { url }
    let url: URL
    let file: ProfileFile
    let modified: Date
}

/// Reads the combo files earlier versions kept in Application Support.
final class ProfileManager {
    static let shared = ProfileManager()

    private(set) var templates: [SavedTemplate] = []
    private(set) var imported: [SavedTemplate] = []

    private init() {
        let base = SettingsStore.shared.fileURL.deletingLastPathComponent()
        let profilesDir = base.appendingPathComponent("Profiles", isDirectory: true)
        templates = Self.load(in: profilesDir)
        imported = Self.load(in: profilesDir.appendingPathComponent("Imported", isDirectory: true))
    }

    private static func load(in dir: URL) -> [SavedTemplate] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension.lowercased() == "tpt" }.compactMap { url in
            guard let f = try? ProfileValidator.load(url) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return SavedTemplate(url: url, file: f, modified: date)
        }.sorted { $0.file.name.localizedCompare($1.file.name) == .orderedAscending }
    }
}

// MARK: - Labels

extension Gesture {
    var fullTitle: String { "\(group.title) · \(title)" }
}

extension ActionConfig {
    /// One line for a tile, a set or the import review.
    var readable: String {
        switch kind {
        case .keyboardShortcut: return "Keyboard shortcut \(shortcut?.display ?? "(not recorded)")"
        case .openApp:
            if let url = resolvedAppURL { return "Open \(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))" }
            return "Open app \(appID ?? "")"
        default: return kind.title
        }
    }
}
