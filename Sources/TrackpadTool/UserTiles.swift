import AppKit
import UniformTypeIdentifiers

// MARK: - Combos of your own
//
// On Combo creator you save the rows of your setup you pick as a combo;
// each row becomes a tile on the Combos page. Imported combos work the
// same. Every tile, ready-made or your own, can be hidden from the Combos
// page with the eye button.

/// A combo you made or imported: one tile per row it holds.
struct UserCombo: Codable, Identifiable, Equatable {
    enum Source: String, Codable { case mine, imported }

    var id: String = UUID().uuidString
    var name: String
    var source: Source
    var date: Date = Date()
    var createdWith: String?
    /// Row → gesture key → action: the tiles this combo added (named after it).
    var tiles: [String: [String: ActionConfig]]
    /// Row → id of a tile that already existed (ready-made or your own),
    /// picked for this combo on Combo creator. No new tile for those rows.
    var picks: [String: String]? = nil
    /// Keyboard shortcuts this combo added (from the Shortcuts page); a
    /// picked existing set is in `picks["shortcuts"]`.
    var keys: [KeyBinding]? = nil

    var rows: [MoveRow] { MoveRow.allCases.filter { tiles[$0.rawValue] != nil } }

    func move(_ row: MoveRow) -> Move? {
        guard let raw = tiles[row.rawValue] else { return nil }
        var configs: [Gesture: ActionConfig] = [:]
        for g in row.gestures { if let c = raw[g.key], c.kind != .macDefault { configs[g] = c } }
        return Move(id: "user.\(id).\(row.rawValue)", row: row, name: name,
                    summary: source == .mine ? "your own" : "imported",
                    symbol: source == .mine ? "person.crop.square" : "square.and.arrow.down",
                    category: .other,
                    why: source == .mine ? "A combo you saved on Combo creator." : "A combo you imported.",
                    actions: configs.mapValues(\.kind), configs: configs, comboID: id)
    }

    var moves: [Move] { rows.compactMap(move) }
}

/// A set of keyboard shortcuts for the Shortcuts page: built in, your own
/// or imported.
struct ShortcutSet: Identifiable {
    let id: String
    let name: String
    let summary: String
    let symbol: String
    let bindings: [KeyBinding]
    /// The combo a set of your own or imported belongs to.
    var comboID: String? = nil
    var source: UserCombo.Source? = nil

    /// "⌃⌥← Snap left half", one per shortcut.
    var lines: [String] {
        bindings.compactMap { k in
            guard let sc = k.shortcut, k.action.kind != .macDefault else { return nil }
            return "\(sc.display) \(k.action.readable.replacingOccurrences(of: "…", with: ""))"
        }
    }
}

enum ShortcutCatalog {
    static let shortcutsKey = "shortcuts"

    private static func key(_ code: UInt16, _ display: String, _ kind: ActionKind) -> KeyBinding {
        // ⌃⌥ on every built-in shortcut: rarely used by apps.
        let mods = CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue
        return KeyBinding(shortcut: Shortcut(keyCode: code, modifiers: mods, display: "⌃⌥" + display),
                          action: ActionConfig(kind: kind))
    }

    static let sets: [ShortcutSet] = [
        ShortcutSet(id: "keys.snapping", name: "Snapping keys", summary: "⌃⌥ + arrows", symbol: "rectangle.split.2x1",
                    bindings: [key(123, "←", .snapLeft), key(124, "→", .snapRight),
                               key(126, "↑", .maximizeWindow), key(125, "↓", .restoreWindowSize),
                               key(8, "C", .centerWindow)]),
        ShortcutSet(id: "keys.windows", name: "Window keys", summary: "minimize, hide, desktop", symbol: "macwindow",
                    bindings: [key(46, "M", .minimizeWindow), key(4, "H", .hideAllApps),
                               key(2, "D", .showDesktop), key(15, "R", .restoreAllMinimized)]),
        ShortcutSet(id: "keys.media", name: "Media keys", summary: "play, tracks, volume", symbol: "music.note",
                    bindings: [key(49, "Space", .playPause), key(43, ",", .previousTrack), key(47, ".", .nextTrack),
                               key(126, "↑", .volumeUp), key(125, "↓", .volumeDown)]),
    ]
}

extension MoveRow {
    /// The part of a .tpt file this row belongs to.
    var part: ComboPart {
        switch self {
        case .threeSwipes, .threeClick: return .threeFingers
        case .fourSwipes, .fourClick: return .fourFingers
        case .corners: return .cornerClicks
        case .tipTap: return .tipTap
        case .edgeSwipes: return .edgeSwipes
        case .forcePress: return .forcePress
        }
    }

    /// A short arrow or corner mark for one gesture of the row.
    func mark(_ g: Gesture) -> String {
        switch g {
        case .threeSwipeUp, .fourSwipeUp: return "↑"
        case .threeSwipeDown, .fourSwipeDown: return "↓"
        case .threeSwipeLeft, .fourSwipeLeft: return "←"
        case .threeSwipeRight, .fourSwipeRight: return "→"
        case .cornerTopLeft: return "↖"
        case .cornerTopRight: return "↗"
        case .cornerBottomLeft: return "↙"
        case .cornerBottomRight: return "↘"
        case .tipTapLeft, .edgeLeft: return "←"
        case .tipTapRight, .edgeRight: return "→"
        case .edgeTop: return "↓"
        case .edgeBottom: return "↑"
        case .forcePress: return "Press"
        case .forceTopLeft: return "Press ↖"
        case .forceTopRight: return "Press ↗"
        case .forceBottomLeft: return "Press ↙"
        case .forceBottomRight: return "Press ↘"
        default: return "Click"
        }
    }
}

extension SettingsStore {
    // MARK: Tiles

    /// Every tile of a row: ready-made first, then your own and imported.
    func allTiles(for row: MoveRow) -> [Move] {
        if let hit = tileCache[row] { return hit }
        let tiles = MoveCatalog.moves(for: row) + settings.userCombos.compactMap { $0.move(row) }
        tileCache[row] = tiles
        return tiles
    }

    /// The tiles shown on Combos: hidden ones left out, except the chosen one.
    func visibleTiles(for row: MoveRow, keeping chosen: String? = nil) -> [Move] {
        allTiles(for: row).filter { !isHidden($0.id) || $0.id == chosen }
    }

    func findMove(_ id: String) -> Move? {
        if let m = MoveCatalog.move(id) { return m }
        for c in settings.userCombos { if let m = c.moves.first(where: { $0.id == id }) { return m } }
        return nil
    }

    func isHidden(_ id: String) -> Bool { settings.hiddenTiles.contains(id) }

    func setHidden(_ ids: [String], _ hidden: Bool) {
        var s = settings
        var set = Set(s.hiddenTiles)
        for id in ids { if hidden { set.insert(id) } else { set.remove(id) } }
        s.hiddenTiles = set.sorted()
        settings = s
    }

    /// What one gesture of the row does now, in a few words.
    func setupLines(_ row: MoveRow) -> [String] {
        row.gestures.compactMap { g in
            let c = settings.bindings[g.key] ?? .macDefault
            guard c.kind != .macDefault else { return nil }
            let text = c.readable.replacingOccurrences(of: "…", with: "")
            return row.kind == .click && row.gestures.count == 1 ? text : "\(row.mark(g)) \(text)"
        }
    }

    /// Every tile of a combo: the ones it added and the ones it picked.
    func comboMoves(_ combo: UserCombo) -> [Move] {
        MoveRow.allCases.compactMap { row in
            if let m = combo.move(row) { return m }
            if let id = combo.picks?[row.rawValue] { return findMove(id) }
            return nil
        }
    }

    /// A combo's shortcut set: the one it added or the one it picked.
    func comboShortcutSet(_ combo: UserCombo) -> ShortcutSet? {
        if let keys = combo.keys, !keys.isEmpty { return findShortcutSet("user.\(combo.id).keys") }
        if let id = combo.picks?[ShortcutCatalog.shortcutsKey] { return findShortcutSet(id) }
        return nil
    }

    /// The tile of your own or imported a Move belongs to can be deleted;
    /// ready-made tiles can't (only hidden).
    func canDelete(_ move: Move) -> Bool { move.comboID != nil }

    /// Deletes one tile of your own or imported. Its combo goes too once
    /// it holds nothing else.
    func deleteTile(_ move: Move) {
        guard let cid = move.comboID, let i = settings.userCombos.firstIndex(where: { $0.id == cid }) else { return }
        var s = settings
        s.userCombos[i].tiles[move.row.rawValue] = nil
        if s.userCombos[i].tiles.isEmpty && (s.userCombos[i].picks ?? [:]).isEmpty
            && (s.userCombos[i].keys ?? []).isEmpty {
            s.userCombos.remove(at: i)
        }
        s.hiddenTiles.removeAll { $0 == move.id }
        for (row, id) in s.comboChoices where id == move.id { s.comboChoices[row] = nil }
        settings = s
        Log.breadcrumb("Combo creator: deleted a tile")
    }

    // MARK: Loading a ready combo

    struct ComboGroup: Identifiable {
        let title: String
        let combos: [ReadyCombo]
        var id: String { title }
    }

    /// The combos for a "Load a combo" menu, in groups.
    var comboGroups: [ComboGroup] {
        let all = allCombos
        return [ComboGroup(title: "Built in", combos: all.filter { $0.source == nil }),
                ComboGroup(title: "Yours", combos: all.filter { $0.source == .mine }),
                ComboGroup(title: "Imported", combos: all.filter { $0.source == .imported })]
            .filter { !$0.combos.isEmpty }
    }

    /// Every combo to load: built in first, then yours and imported.
    var allCombos: [ReadyCombo] {
        MoveCatalog.combos + settings.userCombos.compactMap { c in
            var moves: [MoveRow: String] = [:]
            for row in MoveRow.allCases {
                if c.tiles[row.rawValue] != nil {
                    moves[row] = "user.\(c.id).\(row.rawValue)"
                } else if let id = c.picks?[row.rawValue], findMove(id) != nil {
                    moves[row] = id
                }
            }
            let keySet = comboShortcutSet(c)?.id
            guard !moves.isEmpty || keySet != nil else { return nil }
            return ReadyCombo(id: "user.\(c.id)", name: c.name, moves: moves, keySet: keySet, source: c.source)
        }
    }

    /// Asks before a ready combo replaces rows you set up by hand. True =
    /// go ahead. `aboveMenus`: from the glass menu, whose window sits above
    /// ordinary alerts.
    func confirmLoad(_ combo: ReadyCombo, aboveMenus: Bool = false) -> Bool {
        let custom = customComboRows
        guard !custom.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = "Load “\(combo.name)”?"
        alert.informativeText = "This replaces your changes in: \(custom.map(\.title).joined(separator: ", "))."
        alert.addButton(withTitle: "Load")
        alert.addButton(withTitle: "Cancel")
        if aboveMenus {
            alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        }
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Shortcut sets

    /// Every shortcut set: built in first, then your own and imported.
    func allShortcutSets() -> [ShortcutSet] {
        ShortcutCatalog.sets + settings.userCombos.compactMap { c in
            guard let keys = c.keys, !keys.isEmpty else { return nil }
            return ShortcutSet(id: "user.\(c.id).keys", name: c.name,
                               summary: c.source == .mine ? "your own" : "imported",
                               symbol: c.source == .mine ? "person.crop.square" : "square.and.arrow.down",
                               bindings: keys, comboID: c.id, source: c.source)
        }
    }

    func findShortcutSet(_ id: String) -> ShortcutSet? { allShortcutSets().first { $0.id == id } }

    /// Your keyboard shortcuts become the set's (they replace the ones you had).
    func applyShortcutSet(_ set: ShortcutSet) {
        var s = settings
        s.keyShortcuts = set.bindings.map { KeyBinding(shortcut: $0.shortcut, action: $0.action) }
        for k in set.bindings { if let m = k.action.kind.module { s.modules[m.rawValue] = true } }
        settings = s
        Log.breadcrumb("Shortcuts: loaded a set")
    }

    /// The set your shortcuts match now, if any.
    var currentShortcutSet: ShortcutSet? { currentShortcutSet(in: allShortcutSets()) }

    func currentShortcutSet(in sets: [ShortcutSet]) -> ShortcutSet? {
        let now = currentKeys
        return sets.first { set in
            set.bindings.count == now.count && zip(set.bindings, now).allSatisfy {
                $0.shortcut == $1.shortcut && $0.action == $1.action
            }
        }
    }

    /// Your shortcuts now, without empty ones.
    var currentKeys: [KeyBinding] {
        settings.keyShortcuts.filter { $0.shortcut != nil && $0.action.kind != .macDefault }
    }

    /// Saves your current shortcuts as a set of your own.
    @discardableResult
    func saveShortcutSet(named name: String) -> UserCombo? {
        let keys = currentKeys
        guard !keys.isEmpty else { return nil }
        let combo = UserCombo(name: uniqueComboName(name), source: .mine, createdWith: Self.appVersion,
                              tiles: [:], keys: keys)
        var s = settings
        s.userCombos.insert(combo, at: 0)
        settings = s
        Log.breadcrumb("Combo creator: saved a shortcut set")
        return combo
    }

    func deleteShortcutSet(_ set: ShortcutSet) {
        guard let cid = set.comboID, let i = settings.userCombos.firstIndex(where: { $0.id == cid }) else { return }
        var s = settings
        s.userCombos[i].keys = nil
        if s.userCombos[i].tiles.isEmpty && (s.userCombos[i].picks ?? [:]).isEmpty
            && (s.userCombos[i].keys ?? []).isEmpty { s.userCombos.remove(at: i) }
        s.hiddenTiles.removeAll { $0 == set.id }
        settings = s
        Log.breadcrumb("Combo creator: deleted a shortcut set")
    }

    // MARK: Sets in a menu

    /// A row's tiles for a "Load a set" menu, in groups: built in, yours,
    /// imported. Hidden ones are left out, except the one in use.
    struct SetGroup: Identifiable {
        let title: String
        let moves: [Move]
        var id: String { title }
    }

    func setGroups(for row: MoveRow, keeping chosen: String? = nil) -> [SetGroup] {
        let tiles = visibleTiles(for: row, keeping: chosen)
        func source(_ m: Move) -> UserCombo.Source? {
            guard let cid = m.comboID else { return nil }
            return settings.userCombos.first { $0.id == cid }?.source
        }
        let groups: [(String, [Move])] = [
            ("Built in", tiles.filter { $0.comboID == nil }),
            ("Yours", tiles.filter { source($0) == .mine }),
            ("Imported", tiles.filter { source($0) == .imported }),
        ]
        return groups.filter { !$0.1.isEmpty }.map { SetGroup(title: $0.0, moves: $0.1) }
    }

    /// One row of your setup as a tile of your own, without a whole combo.
    @discardableResult
    func saveTile(_ row: MoveRow, named name: String) -> UserCombo? {
        var raw: [String: ActionConfig] = [:]
        for g in row.gestures { if let c = settings.bindings[g.key], c.kind != .macDefault { raw[g.key] = c } }
        guard !raw.isEmpty else { return nil }
        let combo = UserCombo(name: uniqueComboName(name), source: .mine, createdWith: Self.appVersion,
                              tiles: [row.rawValue: raw])
        var s = settings
        s.userCombos.insert(combo, at: 0)
        s.comboChoices[row.rawValue] = "user.\(combo.id).\(row.rawValue)"
        settings = s
        Log.breadcrumb("Combo creator: saved \(row.title) as a tile")
        return combo
    }

    // MARK: Saving, deleting

    /// Saves a combo from Combo creator: per row either your current setup
    /// ("setup", which becomes a new tile named after the combo) or a tile
    /// that already exists (its id).
    @discardableResult
    func saveCombo(named name: String, picks: [MoveRow: String], keyPick: String? = nil) -> UserCombo? {
        var tiles: [String: [String: ActionConfig]] = [:]
        var refs: [String: String] = [:]
        for row in MoveRow.allCases {
            guard let pick = picks[row] else { continue }
            if pick == "setup" {
                guard comboRowIsOn(row) else { continue }
                var raw: [String: ActionConfig] = [:]
                for g in row.gestures { if let c = settings.bindings[g.key], c.kind != .macDefault { raw[g.key] = c } }
                if !raw.isEmpty { tiles[row.rawValue] = raw }
            } else if findMove(pick) != nil {
                refs[row.rawValue] = pick
            }
        }
        var keys: [KeyBinding]? = nil
        if let kp = keyPick {
            if kp == "setup" {
                if !currentKeys.isEmpty { keys = currentKeys }
            } else if findShortcutSet(kp) != nil {
                refs[ShortcutCatalog.shortcutsKey] = kp
            }
        }
        guard !tiles.isEmpty || !refs.isEmpty || keys != nil else { return nil }
        let combo = UserCombo(name: uniqueComboName(name), source: .mine, createdWith: Self.appVersion,
                              tiles: tiles, picks: refs.isEmpty ? nil : refs, keys: keys)
        var s = settings
        s.userCombos.insert(combo, at: 0)
        // Rows saved from your setup now show the new tile as chosen.
        for row in combo.rows { s.comboChoices[row.rawValue] = "user.\(combo.id).\(row.rawValue)" }
        settings = s
        Log.breadcrumb("Combo creator: saved a combo with \(tiles.count) new tile(s), \(refs.count) picked")
        return combo
    }

    /// A name not used yet by another combo of yours: "Name", "Name 2"…
    func uniqueComboName(_ name: String) -> String {
        let base = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        let used = Set(settings.userCombos.map { $0.name.lowercased() })
        guard used.contains(base.lowercased()) else { return base }
        var n = 2
        while used.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    func deleteCombo(_ combo: UserCombo) {
        var s = settings
        s.userCombos.removeAll { $0.id == combo.id }
        let prefix = "user.\(combo.id)."
        s.hiddenTiles.removeAll { $0.hasPrefix(prefix) }
        for (row, id) in s.comboChoices where id.hasPrefix(prefix) { s.comboChoices[row] = nil }
        settings = s
        Log.breadcrumb("Combo creator: deleted a \(combo.source.rawValue) combo")
    }

    static var appVersion: String {
        AppInfo.version
    }

    // MARK: Files

    /// The tiles a .tpt file holds for the Combos page.
    static func tiles(from f: ProfileFile) -> [String: [String: ActionConfig]] {
        var tiles: [String: [String: ActionConfig]] = [:]
        for row in MoveRow.allCases {
            if let parts = f.parts, !parts.contains(row.part.rawValue) { continue }
            var raw: [String: ActionConfig] = [:]
            for g in row.gestures { if let c = f.bindings[g.key], c.kind != .macDefault { raw[g.key] = c } }
            if !raw.isEmpty { tiles[row.rawValue] = raw }
        }
        return tiles
    }

    /// Things that deserve a look before importing: opening apps, pressing keys.
    static func checks(_ tiles: [String: [String: ActionConfig]]) -> [String] {
        var out: [String] = []
        for row in MoveRow.allCases {
            for g in row.gestures {
                guard let c = tiles[row.rawValue]?[g.key] else { continue }
                switch c.kind {
                case .openApp, .keyboardShortcut, .forceQuit:
                    out.append("\(g.fullTitle): \(c.readable)")
                default: break
                }
            }
        }
        return out
    }

    /// Reads a .tpt file and, after you confirm, adds its tiles under Imported.
    /// Returns a message to show, or nil when you cancelled.
    func importCombo(from url: URL) -> String? {
        Log.breadcrumb("Combo creator: import \(url.pathExtension)")
        let file: ProfileFile
        do {
            file = try ProfileValidator.load(url)
        } catch {
            return "“\(url.lastPathComponent)” wasn’t imported. \(error.localizedDescription)"
        }
        let tiles = Self.tiles(from: file)
        let keys = (file.keyShortcuts ?? []).filter { $0.shortcut != nil && $0.action.kind != .macDefault }
        guard !tiles.isEmpty || !keys.isEmpty else {
            return "“\(file.name)” has no tiles for the Combos page: it doesn’t set three- or four-finger swipes or clicks, or the corners."
        }
        let name = uniqueComboName(file.name)
        let rows = MoveRow.allCases.filter { tiles[$0.rawValue] != nil }
        let alert = NSAlert()
        alert.messageText = "Import “\(name)”?"
        var info = rows.isEmpty ? "" : "Adds a tile to: " + rows.map(\.title).joined(separator: ", ") + "."
        if !keys.isEmpty { info += (info.isEmpty ? "" : "\n") + "Adds a set of \(keys.count) keyboard shortcut\(keys.count == 1 ? "" : "s")." }
        if let v = file.createdWith { info += "\nMade with TrackpadTool \(v)." }
        let checks = Self.checks(tiles)
        if !checks.isEmpty { info += "\n\nCheck these first:\n" + checks.map { "• " + $0 }.joined(separator: "\n") }
        alert.informativeText = info
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        var s = settings
        s.userCombos.insert(UserCombo(name: name, source: .imported, createdWith: file.createdWith, tiles: tiles,
                                      keys: keys.isEmpty ? nil : keys), at: 0)
        settings = s
        return "Imported “\(name)”: its tiles are on the Combos page."
    }

    /// Writes a combo to a .tpt file that TrackpadTool can import.
    func exportCombo(_ combo: UserCombo, to url: URL) -> String {
        var bindings: [String: ActionConfig] = [:]
        var modules: [String: Bool] = [:]
        var parts: [String] = []
        for move in comboMoves(combo) {
            let row = move.row
            modules[row.module.rawValue] = true
            if !parts.contains(row.part.rawValue) { parts.append(row.part.rawValue) }
            for g in row.gestures {
                let c = move.config(for: g)
                guard c.kind != .macDefault else { continue }
                bindings[g.key] = c
                if let m = c.kind.module { modules[m.rawValue] = true }
            }
        }
        var file = ProfileFile(name: combo.name, createdWith: Self.appVersion, created: Date(),
                               modules: modules, bindings: bindings, parts: parts)
        if let set = comboShortcutSet(combo) {
            file.keyShortcuts = set.bindings
            file.parts = (file.parts ?? []) + [ComboPart.shortcuts.rawValue]
            for k in set.bindings { if let m = k.action.kind.module { file.modules[m.rawValue] = true } }
        }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        do {
            try e.encode(file).write(to: url, options: .atomic)
            return "Exported “\(combo.name)”."
        } catch {
            return "Couldn’t export: \(error.localizedDescription)"
        }
    }

    /// Once: every module on, since there are no Modules switches any more
    /// to turn one back on.
    func switchAllModulesOnOnce() {
        guard !settings.allModulesSwitchedOn else { return }
        var s = settings
        for m in ModuleID.allCases { s.modules[m.rawValue] = true }
        s.allModulesSwitchedOn = true
        settings = s
        Log.breadcrumb("Every module switched on (Modules page removed)")
    }

    /// Once: the combo files of earlier versions become tiles of your own
    /// (saved) or imported ones. The files themselves stay where they are.
    func moveOldComboFiles() {
        guard !settings.oldComboFilesMoved else { return }
        let manager = ProfileManager.shared
        var s = settings
        var added = 0
        for (list, source) in [(manager.templates, UserCombo.Source.mine), (manager.imported, .imported)] {
            for t in list {
                let tiles = Self.tiles(from: t.file)
                guard !tiles.isEmpty else { continue }
                s.userCombos.append(UserCombo(name: t.file.name, source: source, date: t.modified,
                                              createdWith: t.file.createdWith, tiles: tiles))
                added += 1
            }
        }
        s.oldComboFilesMoved = true
        settings = s
        if added > 0 { Log.breadcrumb("Combo creator: \(added) older combo file(s) became tiles") }
    }
}
