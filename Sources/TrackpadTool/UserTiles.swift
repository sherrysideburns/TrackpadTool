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
        MoveCatalog.moves(for: row) + settings.userCombos.compactMap { $0.move(row) }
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
            return row.kind == .click ? text : "\(row.mark(g)) \(text)"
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

    /// The tile of your own or imported a Move belongs to can be deleted;
    /// ready-made tiles can't (only hidden).
    func canDelete(_ move: Move) -> Bool { move.comboID != nil }

    /// Deletes one tile of your own or imported. Its combo goes too once
    /// it holds nothing else.
    func deleteTile(_ move: Move) {
        guard let cid = move.comboID, let i = settings.userCombos.firstIndex(where: { $0.id == cid }) else { return }
        var s = settings
        s.userCombos[i].tiles[move.row.rawValue] = nil
        if s.userCombos[i].tiles.isEmpty && (s.userCombos[i].picks ?? [:]).isEmpty {
            s.userCombos.remove(at: i)
        }
        s.hiddenTiles.removeAll { $0 == move.id }
        for (row, id) in s.comboChoices where id == move.id { s.comboChoices[row] = nil }
        settings = s
        Log.breadcrumb("Combo creator: deleted a tile")
    }

    // MARK: Saving, deleting

    /// Saves a combo from Combo creator: per row either your current setup
    /// ("setup", which becomes a new tile named after the combo) or a tile
    /// that already exists (its id).
    @discardableResult
    func saveCombo(named name: String, picks: [MoveRow: String]) -> UserCombo? {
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
        guard !tiles.isEmpty || !refs.isEmpty else { return nil }
        let combo = UserCombo(name: uniqueComboName(name), source: .mine, createdWith: Self.appVersion,
                              tiles: tiles, picks: refs.isEmpty ? nil : refs)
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

    /// Saves the chosen rows of the current setup as a combo of your own.
    @discardableResult
    func saveCombo(named name: String, rows: [MoveRow]) -> UserCombo? {
        var tiles: [String: [String: ActionConfig]] = [:]
        for row in rows where comboRowIsOn(row) {
            var raw: [String: ActionConfig] = [:]
            for g in row.gestures { if let c = settings.bindings[g.key], c.kind != .macDefault { raw[g.key] = c } }
            if !raw.isEmpty { tiles[row.rawValue] = raw }
        }
        guard !tiles.isEmpty else { return nil }
        let combo = UserCombo(name: uniqueComboName(name), source: .mine, createdWith: Self.appVersion, tiles: tiles)
        var s = settings
        s.userCombos.insert(combo, at: 0)
        // The rows now show the new tile as chosen.
        for row in combo.rows { s.comboChoices[row.rawValue] = "user.\(combo.id).\(row.rawValue)" }
        settings = s
        Log.breadcrumb("Combo creator: saved a combo with \(tiles.count) tile(s)")
        return combo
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
        guard !tiles.isEmpty else {
            return "“\(file.name)” has no tiles for the Combos page: it doesn’t set three- or four-finger swipes or clicks, or the corners."
        }
        let name = uniqueComboName(file.name)
        let rows = MoveRow.allCases.filter { tiles[$0.rawValue] != nil }
        let alert = NSAlert()
        alert.messageText = "Import “\(name)”?"
        var info = "Adds a tile to: " + rows.map(\.title).joined(separator: ", ") + "."
        if let v = file.createdWith { info += "\nMade with TrackpadTool \(v)." }
        let checks = Self.checks(tiles)
        if !checks.isEmpty { info += "\n\nCheck these first:\n" + checks.map { "• " + $0 }.joined(separator: "\n") }
        alert.informativeText = info
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        var s = settings
        s.userCombos.insert(UserCombo(name: name, source: .imported, createdWith: file.createdWith, tiles: tiles), at: 0)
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
        let file = ProfileFile(name: combo.name, createdWith: Self.appVersion, created: Date(),
                               modules: modules, bindings: bindings, parts: parts)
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
