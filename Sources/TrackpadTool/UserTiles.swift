import AppKit
import UniformTypeIdentifiers

// MARK: - Tiles and combos of your own
//
// A tile is one row's setup (for example your own three-finger swipes). A
// combo is a set of tiles: per row one tile, or off. You save a tile on the
// Combos page ("Save as tile"), and put tiles together into a combo in Combo
// creator. Every tile, ready-made or your own, can be hidden from the Combos
// page with the eye button.

enum TileSource: String, Codable { case mine, imported }

/// One row's setup of your own, or imported.
struct UserTile: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var row: String
    var source: TileSource = .mine
    var date: Date = Date()
    var createdWith: String?
    /// Gesture key → action.
    var configs: [String: ActionConfig]

    var moveRow: MoveRow? { MoveRow(rawValue: row) }
    var moveID: String { "user.\(id)" }

    var move: Move? {
        guard let r = moveRow else { return nil }
        var c: [Gesture: ActionConfig] = [:]
        for g in r.gestures { if let x = configs[g.key], x.kind != .macDefault { c[g] = x } }
        return Move(id: moveID, row: r, name: name,
                    summary: source == .mine ? "your own" : "imported",
                    symbol: source == .mine ? "person.crop.square" : "square.and.arrow.down",
                    category: .other,
                    why: source == .mine ? "A tile you saved on the Combos page." : "A tile you imported.",
                    actions: c.mapValues(\.kind), configs: c)
    }
}

/// A set of tiles: per row a tile (by move id), rows left out are off.
struct SavedCombo: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var source: TileSource = .mine
    var date: Date = Date()
    var createdWith: String?
    /// Row → move id (a ready-made tile like "threeSwipes.windows", or "user.<tile id>").
    var picks: [String: String]

    var asReady: ReadyCombo {
        var m: [MoveRow: String] = [:]
        for (k, v) in picks { if let r = MoveRow(rawValue: k) { m[r] = v } }
        return ReadyCombo(id: "mine.\(id)", name: name, moves: m)
    }
}

/// The combos of 0.3 builds before tiles and combos were separate; turned
/// into tiles plus a combo at launch (see migrateUserCombos).
struct UserCombo: Codable, Identifiable, Equatable {
    enum Source: String, Codable { case mine, imported }

    var id: String = UUID().uuidString
    var name: String
    var source: Source
    var date: Date = Date()
    var createdWith: String?
    /// Row → gesture key → action.
    var tiles: [String: [String: ActionConfig]]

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

extension MoveRow {
    /// The part of a .tpt file this row belongs to.
    var part: ComboPart {
        switch self {
        case .threeSwipes, .threeClick: return .threeFingers
        case .fourSwipes, .fourClick: return .fourFingers
        case .corners: return .cornerClicks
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
        default: return "Click"
        }
    }
}

extension SettingsStore {
    // MARK: Tiles

    /// Every tile of a row: ready-made first, then your own and imported.
    func allTiles(for row: MoveRow) -> [Move] {
        MoveCatalog.moves(for: row) + settings.myTiles.filter { $0.row == row.rawValue }.compactMap(\.move)
    }

    /// The tiles shown on Combos: hidden ones left out, except the chosen one.
    func visibleTiles(for row: MoveRow, keeping chosen: String? = nil) -> [Move] {
        allTiles(for: row).filter { !isHidden($0.id) || $0.id == chosen }
    }

    func findMove(_ id: String) -> Move? {
        if let m = MoveCatalog.move(id) { return m }
        return settings.myTiles.first { $0.moveID == id }?.move
    }

    func userTile(_ moveID: String) -> UserTile? { settings.myTiles.first { $0.moveID == moveID } }

    func isHidden(_ id: String) -> Bool { settings.hiddenTiles.contains(id) }

    func setHidden(_ ids: [String], _ hidden: Bool) {
        var s = settings
        var set = Set(s.hiddenTiles)
        for id in ids { if hidden { set.insert(id) } else { set.remove(id) } }
        s.hiddenTiles = set.sorted()
        settings = s
    }

    // MARK: Combos

    /// The predefined combos, then yours and imported ones.
    var allCombos: [ReadyCombo] { MoveCatalog.combos + settings.myCombos.map(\.asReady) }

    /// Combos that use a tile (to warn before deleting it).
    func combos(using moveID: String) -> [String] {
        allCombos.filter { $0.moves.values.contains(moveID) }.map(\.name)
    }

    // MARK: Custom

    /// A row's own setup ("Custom") remembered while a tile is chosen.
    func customSetup(_ row: MoveRow) -> [String: ActionConfig]? {
        let c = settings.customSetups[row.rawValue]
        return (c?.isEmpty ?? true) ? nil : c
    }

    /// Puts a row back on its own setup.
    func applyCustom(_ row: MoveRow) {
        guard let saved = customSetup(row) else { return }
        var s = settings
        for g in row.gestures { s.bindings[g.key] = saved[g.key] }
        s.modules[row.module.rawValue] = true
        for c in saved.values { if let m = c.kind.module { s.modules[m.rawValue] = true } }
        settings = s
    }

    /// Remembers the row's setup as its Custom one when it's not a tile.
    func rememberCustom(_ row: MoveRow, into s: inout Settings) {
        guard comboRowIsOn(row), currentMove(row) == nil else { return }
        var saved: [String: ActionConfig] = [:]
        for g in row.gestures { if let c = s.bindings[g.key], c.kind != .macDefault { saved[g.key] = c } }
        if !saved.isEmpty { s.customSetups[row.rawValue] = saved }
    }

    // MARK: Names

    private func unique(_ name: String, among used: [String]) -> String {
        let base = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        let taken = Set(used.map { $0.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var n = 2
        while taken.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    func uniqueTileName(_ name: String, row: MoveRow) -> String {
        unique(name, among: allTiles(for: row).map(\.name))
    }

    func uniqueComboName(_ name: String) -> String { unique(name, among: allCombos.map(\.name)) }

    // MARK: Saving, deleting

    /// Saves a row's current setup as a tile of your own and chooses it.
    @discardableResult
    func saveTile(_ row: MoveRow, named name: String) -> UserTile? {
        var configs: [String: ActionConfig] = [:]
        for g in row.gestures { if let c = settings.bindings[g.key], c.kind != .macDefault { configs[g.key] = c } }
        guard !configs.isEmpty else { return nil }
        let tile = UserTile(name: uniqueTileName(name, row: row), row: row.rawValue,
                            createdWith: Self.appVersion, configs: configs)
        var s = settings
        s.myTiles.append(tile)
        s.comboChoices[row.rawValue] = tile.moveID
        s.customSetups[row.rawValue] = configs
        settings = s
        Log.breadcrumb("Saved a tile for \(row.title)")
        return tile
    }

    func deleteTile(_ tile: UserTile) {
        var s = settings
        s.myTiles.removeAll { $0.id == tile.id }
        s.hiddenTiles.removeAll { $0 == tile.moveID }
        for (row, id) in s.comboChoices where id == tile.moveID { s.comboChoices[row] = nil }
        for i in s.myCombos.indices {
            for (row, id) in s.myCombos[i].picks where id == tile.moveID { s.myCombos[i].picks[row] = nil }
        }
        settings = s
        Log.breadcrumb("Deleted a tile")
    }

    @discardableResult
    func saveCombo(named name: String, picks: [MoveRow: String]) -> SavedCombo {
        var p: [String: String] = [:]
        for (r, id) in picks { p[r.rawValue] = id }
        let combo = SavedCombo(name: uniqueComboName(name), createdWith: Self.appVersion, picks: p)
        var s = settings
        s.myCombos.append(combo)
        settings = s
        Log.breadcrumb("Saved a combo with \(p.count) tile(s)")
        return combo
    }

    func deleteCombo(_ combo: SavedCombo) {
        var s = settings
        s.myCombos.removeAll { $0.id == combo.id }
        settings = s
        Log.breadcrumb("Deleted a combo")
    }

    static var appVersion: String { AppInfo.version }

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

    /// Reads a .tpt file and, after you confirm, adds its tiles (one per row,
    /// named after the file) and a combo of them. Returns a message, or nil
    /// when you cancelled.
    func importCombo(from url: URL) -> String? {
        Log.breadcrumb("Combo creator: import \(url.pathExtension)")
        let file: ProfileFile
        do {
            file = try ProfileValidator.load(url)
        } catch {
            return "“\(url.lastPathComponent)” wasn’t imported. \(error.localizedDescription)"
        }
        let tiles = Self.tiles(from: file)
        guard !tiles.isEmpty else {
            return "“\(file.name)” has no tiles for the Combos page: it doesn’t set three- or four-finger swipes or clicks, or the corners."
        }
        let name = uniqueComboName(file.name)
        let rows = MoveRow.allCases.filter { tiles[$0.rawValue] != nil }
        let alert = NSAlert()
        alert.messageText = "Import “\(name)”?"
        var info = "Adds a tile to: " + rows.map(\.title).joined(separator: ", ") + ", and a combo of them."
        if let v = file.createdWith { info += "\nMade with TrackpadTool \(v)." }
        let checks = Self.checks(tiles)
        if !checks.isEmpty { info += "\n\nCheck these first:\n" + checks.map { "• " + $0 }.joined(separator: "\n") }
        alert.informativeText = info
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        var s = settings
        var picks: [String: String] = [:]
        for row in rows {
            let tile = UserTile(name: uniqueTileName(file.name, row: row), row: row.rawValue, source: .imported,
                                createdWith: file.createdWith, configs: tiles[row.rawValue] ?? [:])
            s.myTiles.append(tile)
            picks[row.rawValue] = tile.moveID
        }
        s.myCombos.append(SavedCombo(name: name, source: .imported, createdWith: file.createdWith, picks: picks))
        settings = s
        return "Imported “\(name)”: its tiles are on the Combos page, and the combo is under Combos."
    }

    /// Writes rows of tiles to a .tpt file that TrackpadTool can import.
    private func exportFile(named name: String, moves: [Move], to url: URL) -> String {
        var bindings: [String: ActionConfig] = [:]
        var modules: [String: Bool] = [:]
        var parts: [String] = []
        for move in moves {
            modules[move.row.module.rawValue] = true
            if !parts.contains(move.row.part.rawValue) { parts.append(move.row.part.rawValue) }
            for g in move.row.gestures {
                let c = move.config(for: g)
                guard c.kind != .macDefault else { continue }
                bindings[g.key] = c
                if let m = c.kind.module { modules[m.rawValue] = true }
            }
        }
        let file = ProfileFile(name: name, createdWith: Self.appVersion, created: Date(),
                               modules: modules, bindings: bindings, parts: parts)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        do {
            try e.encode(file).write(to: url, options: .atomic)
            return "Exported “\(name)”."
        } catch {
            return "Couldn’t export: \(error.localizedDescription)"
        }
    }

    func exportCombo(_ combo: ReadyCombo, to url: URL) -> String {
        exportFile(named: combo.name, moves: MoveRow.allCases.compactMap { r in combo.moves[r].flatMap(findMove) }, to: url)
    }

    func exportTile(_ move: Move, to url: URL) -> String {
        exportFile(named: move.name, moves: [move], to: url)
    }

    /// Once: the combos of earlier 0.3 builds become tiles plus a combo. The
    /// tile ids keep the old move ids, so choices and hidden tiles stay.
    func migrateUserCombos() {
        guard !settings.userCombos.isEmpty else { return }
        var s = settings
        for old in s.userCombos {
            var picks: [String: String] = [:]
            for row in old.rows {
                let tile = UserTile(id: "\(old.id).\(row.rawValue)", name: old.name, row: row.rawValue,
                                    source: old.source == .mine ? .mine : .imported, date: old.date,
                                    createdWith: old.createdWith, configs: old.tiles[row.rawValue] ?? [:])
                if !s.myTiles.contains(where: { $0.id == tile.id }) { s.myTiles.append(tile) }
                picks[row.rawValue] = tile.moveID
            }
            s.myCombos.append(SavedCombo(id: old.id, name: old.name, source: old.source == .mine ? .mine : .imported,
                                         date: old.date, createdWith: old.createdWith, picks: picks))
        }
        s.userCombos = []
        settings = s
        Log.breadcrumb("Combos of earlier builds became tiles and combos")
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
