import AppKit

// MARK: - Combo rows, moves and combos
//
// The Combos screen is the friendly front of the app: a *combo* is what
// the trackpad does as a whole, made of one *move* (a tile) per row. A row
// is a kind of gesture (three-finger swipes, a four-finger click, the
// corners…). Choosing a tile simply writes the gesture bindings that the
// Gestures page (Advanced) edits, so both always agree.

/// A kind of gesture that holds one move.
enum MoveRow: String, CaseIterable, Identifiable {
    case threeSwipes, fourSwipes, threeClick, fourClick, corners
    // Rows without tiles on the normal Combos page, with sets in Advanced
    // mode and on Combo creator.
    case tipTap, edgeSwipes, forcePress

    var id: String { rawValue }

    /// The rows of the Combos page and the menu bar, with tiles.
    static let main: [MoveRow] = [.threeSwipes, .fourSwipes, .threeClick, .fourClick, .corners]
    /// TipTap, edge swipes and force press ("More gestures").
    static let extras: [MoveRow] = [.tipTap, .edgeSwipes, .forcePress]

    /// The gesture group of an extra row.
    var group: GestureGroup? {
        switch self {
        case .tipTap: return .tipTap
        case .edgeSwipes: return .edgeSwipes
        case .forcePress: return .forcePress
        default: return nil
        }
    }

    init?(group: GestureGroup) {
        guard let row = MoveRow.extras.first(where: { $0.group == group }) else { return nil }
        self = row
    }

    enum Kind { case swipe, click, corner }

    var kind: Kind {
        switch self {
        case .threeSwipes, .fourSwipes: return .swipe
        case .threeClick, .fourClick, .tipTap, .forcePress: return .click
        case .corners: return .corner
        case .edgeSwipes: return .swipe
        }
    }

    var title: String {
        switch self {
        case .threeSwipes: return "Three-finger swipes"
        case .fourSwipes: return "Four-finger swipes"
        case .threeClick: return "Three-finger click"
        case .fourClick: return "Four-finger click"
        case .corners: return "Corner clicks"
        case .tipTap: return "TipTap"
        case .edgeSwipes: return "Edge swipes"
        case .forcePress: return "Force press"
        }
    }

    var symbol: String {
        switch self {
        case .threeSwipes: return "3.circle"
        case .fourSwipes: return "4.circle"
        case .threeClick: return "hand.tap"
        case .fourClick: return "hand.tap.fill"
        case .corners: return "square.dashed"
        case .tipTap: return "hand.point.up.left"
        case .edgeSwipes: return "rectangle.lefthalf.inset.filled.arrow.left"
        case .forcePress: return "hand.tap"
        }
    }

    /// The gestures this row sets, in the order they're explained.
    var gestures: [Gesture] {
        switch self {
        case .threeSwipes: return [.threeSwipeUp, .threeSwipeDown, .threeSwipeLeft, .threeSwipeRight]
        case .fourSwipes: return [.fourSwipeUp, .fourSwipeDown, .fourSwipeLeft, .fourSwipeRight]
        case .threeClick: return [.threeClick]
        case .fourClick: return [.fourClick]
        case .corners: return [.cornerTopLeft, .cornerTopRight, .cornerBottomLeft, .cornerBottomRight]
        case .tipTap: return [.tipTapLeft, .tipTapRight]
        case .edgeSwipes: return [.edgeLeft, .edgeRight, .edgeTop, .edgeBottom]
        case .forcePress: return [.forcePress, .forceTopLeft, .forceTopRight, .forceBottomLeft, .forceBottomRight]
        }
    }

    /// The module that has to be on for these gestures to be read.
    var module: ModuleID {
        switch self {
        case .threeSwipes, .threeClick: return .threeFingers
        case .fourSwipes, .fourClick: return .fourFingers
        case .corners: return .cornerClicks
        case .tipTap: return .tipTap
        case .edgeSwipes: return .edgeSwipes
        case .forcePress: return .forcePress
        }
    }

    /// How a gesture of this row is named in an explanation.
    func direction(_ g: Gesture) -> String {
        switch g {
        case .threeSwipeUp, .fourSwipeUp: return "↑ Up"
        case .threeSwipeDown, .fourSwipeDown: return "↓ Down"
        case .threeSwipeLeft, .fourSwipeLeft: return "← Left"
        case .threeSwipeRight, .fourSwipeRight: return "→ Right"
        case .threeClick, .fourClick: return "Click"
        case .cornerTopLeft: return "Top left"
        case .cornerTopRight: return "Top right"
        case .cornerBottomLeft: return "Bottom left"
        case .cornerBottomRight: return "Bottom right"
        default: return g.title
        }
    }
}

/// A tile: a ready-made set of actions for one row.
struct Move: Identifiable {
    let id: String
    let row: MoveRow
    let name: String
    /// A few words under the name on the tile.
    let summary: String
    let symbol: String
    let category: ActionCategory
    /// One sentence: why you'd want this.
    let why: String
    /// What each gesture of the row does; a gesture left out is macOS's.
    let actions: [Gesture: ActionKind]
    /// The full actions of a tile of your own (shortcuts, apps); nil for
    /// the ready-made tiles.
    var configs: [Gesture: ActionConfig]? = nil
    /// The combo a tile of your own belongs to.
    var comboID: String? = nil

    func action(for g: Gesture) -> ActionKind { actions[g] ?? .macDefault }

    func config(for g: Gesture) -> ActionConfig {
        if let c = configs?[g] { return c }
        let k = action(for: g)
        return k == .macDefault ? .macDefault : ActionConfig(kind: k)
    }
}

/// A ready-made combo: per row the move to use, or nil for "off".
struct ReadyCombo: Identifiable {
    let id: String
    let name: String
    /// Row → tile id (built in, or "user.<combo>.<row>" for your own).
    let moves: [MoveRow: String]
    /// A shortcut set it loads too.
    var keySet: String? = nil
    /// nil = built in.
    var source: UserCombo.Source? = nil
}

enum MoveCatalog {
    /// Every move, in the order the tiles are shown.
    static let all: [Move] = swipeMoves(.threeSwipes) + swipeMoves(.fourSwipes)
        + clickMoves(.threeClick) + clickMoves(.fourClick) + cornerMoves
        + tipTapMoves + edgeMoves + forceMoves

    private static let byRow = Dictionary(grouping: all, by: \.row)
    private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static func moves(for row: MoveRow) -> [Move] { byRow[row] ?? [] }

    static func move(_ id: String) -> Move? { byID[id] }

    /// The ready combos. The ids are saved in setups and combo files, so
    /// they stay even when the names change.
    static let combos: [ReadyCombo] = [
        ReadyCombo(id: "chill", name: "Everyday", moves: [
            .threeSwipes: "threeSwipes.windows", .threeClick: "threeClick.middle", .corners: "corners.media"]),
        ReadyCombo(id: "work", name: "Window manager", moves: [
            .threeSwipes: "threeSwipes.minimize", .fourSwipes: "fourSwipes.snapping",
            .threeClick: "threeClick.middle", .fourClick: "fourClick.desktop"]),
        ReadyCombo(id: "music", name: "Music remote", moves: [
            .threeSwipes: "threeSwipes.media", .threeClick: "threeClick.playPause", .corners: "corners.media"]),
    ]

    // MARK: Definitions

    private static func swipeMoves(_ row: MoveRow) -> [Move] {
        let g = row.gestures   // up, down, left, right
        func m(_ key: String, _ name: String, _ summary: String, _ symbol: String, _ category: ActionCategory,
               _ why: String, up: ActionKind, down: ActionKind, left: ActionKind, right: ActionKind) -> Move {
            Move(id: "\(row.rawValue).\(key)", row: row, name: name, summary: summary, symbol: symbol,
                 category: category, why: why,
                 actions: [g[0]: up, g[1]: down, g[2]: left, g[3]: right])
        }
        return [
            m("windows", "Hide & switch", "apps away and back", "macwindow.on.rectangle", .windows,
              "Clear your screen in one move and get everything back.",
              up: .restoreHiddenApps, down: .hideAllApps, left: .windowSwitcher, right: .windowSwitcher),
            m("minimize", "Minimize", "one window at a time", "minus.rectangle", .windows,
              "Tidy away one window instead of everything.",
              up: .restoreMinimizedWindow, down: .minimizeWindow, left: .windowSwitcher, right: .windowSwitcher),
            m("snapping", "Snapping", "halves, maximize", "rectangle.split.2x1", .snapping,
              "Put two windows side by side without dragging.",
              up: .toggleMaximizeWindow, down: .minimizeWindow, left: .snapLeft, right: .snapRight),
            m("media", "Volume & tracks", "for your music", "music.note", .media,
              "Control your music without leaving what you're doing.",
              up: .volumeSlider, down: .volumeSlider, left: .previousTrack, right: .nextTrack),
            m("tabs", "Tabs", "browse your tabs", "square.on.square", .tabs,
              "Flip through your tabs and open or close them.",
              up: .newTab, down: .closeTab, left: .previousTab, right: .nextTab),
            m("overview", "Desktops", "everything at a glance", "rectangle.3.group", .spaces,
              "See all your windows and desktops in one go.",
              up: .missionControl, down: .showDesktop, left: .previousSpace, right: .nextSpace),
        ]
    }

    private static func clickMoves(_ row: MoveRow) -> [Move] {
        let g = row.gestures[0]
        func m(_ key: String, _ name: String, _ summary: String, _ symbol: String, _ category: ActionCategory,
               _ why: String, _ action: ActionKind) -> Move {
            Move(id: "\(row.rawValue).\(key)", row: row, name: name, summary: summary, symbol: symbol,
                 category: category, why: why, actions: [g: action])
        }
        return [
            m("middle", "Middle click", "links in a new tab", "computermouse", .other,
              "Open links in a new tab and close tabs with one click.", .middleClick),
            m("playPause", "Play or pause", "music", "playpause", .media,
              "Pause your music in one tap.", .playPause),
            m("hideAll", "Hide all apps", "see the desktop", "eye.slash", .windows,
              "Get every app out of the way at once.", .hideAllApps),
            m("mute", "Mute", "sound on or off", "speaker.slash", .media,
              "Silence your Mac instantly.", .mute),
            m("desktop", "Show desktop", "windows aside", "menubar.dock.rectangle", .spaces,
              "Push all windows aside to reach your desktop.", .showDesktop),
            m("missionControl", "Mission Control", "all windows", "rectangle.3.group", .spaces,
              "See all your open windows side by side.", .missionControl),
        ]
    }

    /// Sets for the rows without tiles on the normal Combos page.
    private static let tipTapMoves: [Move] = {
        let row = MoveRow.tipTap
        func m(_ key: String, _ name: String, _ summary: String, _ symbol: String, _ category: ActionCategory,
               _ why: String, left: ActionKind, right: ActionKind) -> Move {
            Move(id: "\(row.rawValue).\(key)", row: row, name: name, summary: summary, symbol: symbol,
                 category: category, why: why, actions: [.tipTapLeft: left, .tipTapRight: right])
        }
        return [
            m("tabs", "Tabs", "previous, next tab", "rectangle.on.rectangle", .tabs,
              "Step through your tabs without letting go.", left: .previousTab, right: .nextTab),
            m("copyPaste", "Copy and paste", "left copy, right paste", "doc.on.doc", .editing,
              "Copy with one tap, paste with the other.", left: .copy, right: .paste),
            m("tracks", "Tracks", "previous, next track", "music.note", .media,
              "Skip songs while you work.", left: .previousTrack, right: .nextTrack),
        ]
    }()

    private static let edgeMoves: [Move] = {
        let row = MoveRow.edgeSwipes
        func m(_ key: String, _ name: String, _ summary: String, _ symbol: String, _ category: ActionCategory,
               _ why: String, left: ActionKind, right: ActionKind, top: ActionKind, bottom: ActionKind) -> Move {
            Move(id: "\(row.rawValue).\(key)", row: row, name: name, summary: summary, symbol: symbol,
                 category: category, why: why,
                 actions: [.edgeLeft: left, .edgeRight: right, .edgeTop: top, .edgeBottom: bottom])
        }
        return [
            m("spaces", "Spaces", "desktops and overview", "square.grid.2x2", .spaces,
              "Move between desktops from the sides, see everything from the top.",
              left: .previousSpace, right: .nextSpace, top: .missionControl, bottom: .appExpose),
            m("snapping", "Snapping", "window to a side", "rectangle.split.2x1", .snapping,
              "Pull a window to the side you swipe from.",
              left: .snapLeft, right: .snapRight, top: .maximizeWindow, bottom: .restoreWindowSize),
            m("clear", "Clear desk", "minimize, bring back", "macwindow", .windows,
              "Sweep every window away from the top and back from the bottom.",
              left: .macDefault, right: .macDefault, top: .minimizeAllWindows, bottom: .restoreAllMinimized),
        ]
    }()

    private static let forceMoves: [Move] = {
        let row = MoveRow.forcePress
        func m(_ key: String, _ name: String, _ summary: String, _ symbol: String, _ category: ActionCategory,
               _ why: String, _ action: ActionKind) -> Move {
            Move(id: "\(row.rawValue).\(key)", row: row, name: name, summary: summary, symbol: symbol,
                 category: category, why: why, actions: [.forcePress: action])
        }
        return [
            m("middle", "Middle click", "links in a new tab", "computermouse", .other,
              "Press firmly to open a link in a new tab.", .middleClick),
            m("playPause", "Play or pause", "music", "playpause", .media,
              "Press firmly to pause or play.", .playPause),
            m("screenshot", "Screenshot", "pick an area", "camera.viewfinder", .screenshots,
              "Press firmly to grab part of the screen.", .screenshotArea),
        ]
    }()

    private static let cornerMoves: [Move] = {
        let row = MoveRow.corners
        func m(_ key: String, _ name: String, _ summary: String, _ symbol: String, _ category: ActionCategory,
               _ why: String, topLeft: ActionKind, topRight: ActionKind,
               bottomLeft: ActionKind, bottomRight: ActionKind) -> Move {
            Move(id: "\(row.rawValue).\(key)", row: row, name: name, summary: summary, symbol: symbol,
                 category: category, why: why,
                 actions: [.cornerTopLeft: topLeft, .cornerTopRight: topRight,
                           .cornerBottomLeft: bottomLeft, .cornerBottomRight: bottomRight])
        }
        return [
            m("media", "Music buttons", "play, next, volume", "music.note", .media,
              "Music buttons in the corners of your trackpad.",
              topLeft: .volumeDown, topRight: .volumeUp, bottomLeft: .playPause, bottomRight: .nextTrack),
            m("snapping", "Snapping", "window to a corner", "rectangle.split.2x2", .snapping,
              "Send the front window to that corner of the screen.",
              topLeft: .snapTopLeft, topRight: .snapTopRight, bottomLeft: .snapBottomLeft, bottomRight: .snapBottomRight),
            m("overview", "See everything", "desktop, Mission Control", "rectangle.3.group", .spaces,
              "Your overviews one corner away.",
              topLeft: .missionControl, topRight: .showDesktop, bottomLeft: .appExpose, bottomRight: .hideAllApps),
        ]
    }()
}

// MARK: - Combos in a set of settings (pure: no saved file involved)

extension Settings {
    /// What a new user starts with: every gesture left to macOS, plus the
    /// rows of the chosen combo (nil = none).
    static func starting(with combo: ReadyCombo?) -> Settings {
        var s = Settings.empty
        // There are no Modules switches, so every action stays available.
        // TipTap, edge swipes and force press have switches of their own on
        // the Combos page: those start off. Marked as done, so the next
        // start doesn't switch them on again.
        for m in ModuleID.allCases { s.modules[m.rawValue] = true }
        for row in MoveRow.extras { s.modules[row.module.rawValue] = false }
        s.allModulesSwitchedOn = true
        if let combo = combo { SettingsStore.put(combo, into: &s, find: MoveCatalog.move) }
        return s
    }

    /// The settings to start with when none could be loaded. Without a
    /// settings file this is a new install; a file that can't be read keeps
    /// giving the Windows-style setup.
    static func whenNothingLoaded(fileExists: Bool) -> Settings {
        fileExists ? .windowsStyle : .starting(with: nil)
    }

    func comboRowIsOn(_ row: MoveRow) -> Bool {
        isOn(row.module) && hasBindings(row)
    }

    func hasBindings(_ row: MoveRow) -> Bool {
        row.gestures.contains { (bindings[$0.key]?.kind ?? .macDefault) != .macDefault }
    }

    /// Whether this setup is that combo (see `SettingsStore.comboMatches`).
    func matches(_ combo: ReadyCombo, find: (String) -> Move?) -> Bool {
        for row in MoveRow.main {
            if let id = combo.moves[row] {
                guard comboRowIsOn(row), let move = find(id), matches(move) else { return false }
            } else if comboRowIsOn(row) {
                return false
            }
        }
        for row in MoveRow.extras {
            if let id = combo.moves[row] {
                guard let move = find(id), matches(move) else { return false }
            }
        }
        return true
    }

    /// Whether every gesture of the tile's row does what the tile does.
    func matches(_ move: Move) -> Bool {
        move.row.gestures.allSatisfy { g in
            let c = bindings[g.key] ?? .macDefault
            let m = move.config(for: g)
            return c.kind == m.kind && c.shortcut == m.shortcut && c.appPath == m.appPath && c.appID == m.appID
        }
    }
}

// MARK: - Reading and writing combos

extension SettingsStore {
    /// A row is on when TrackpadTool handles any of its gestures.
    func comboRowIsOn(_ row: MoveRow) -> Bool {
        settings.comboRowIsOn(row)
    }

    /// The row has actions set in the normal setup (whether or not its
    /// module is on).
    private func hasBindings(_ row: MoveRow) -> Bool {
        settings.hasBindings(row)
    }

    /// A note when these gestures do something else in some apps, so "off"
    /// or a tile doesn't tell the whole story.
    func overrideNote(_ row: MoveRow) -> String? {
        var parts: [String] = []
        if isOn(.perAppGestures) {
            let apps = settings.apps.values.filter { p in row.gestures.contains { p.bindings[$0.key] != nil } }.count
            if apps > 0 { parts.append("different in \(apps) app\(apps == 1 ? "" : "s")") }
        }
        guard !parts.isEmpty else { return nil }
        return "Set up in Advanced: " + parts.joined(separator: ", ") + "."
    }

    /// Actions of the chosen tile that a switched-off module ignores.
    func ignoredActions(_ move: Move) -> Bool {
        move.actions.values.contains { k in k.module.map { !isOn($0) } ?? false }
    }

    /// The tile that matches the row exactly; nil when the row is off or
    /// was changed by hand (shown as "Custom").
    func currentMove(_ row: MoveRow) -> Move? {
        if let hit = currentMoveCache[row] { return hit.move }
        let move = comboRowIsOn(row) ? allTiles(for: row).first { matches($0) } : nil
        currentMoveCache[row] = CachedMove(move: move)
        return move
    }

    /// The tile to show as chosen while a row is off.
    func rememberedMove(_ row: MoveRow) -> Move? {
        settings.comboChoices[row.rawValue].flatMap(findMove)
    }

    /// Whether your setup is this combo: every row it has does what its
    /// tile does (compared by action, not by tile, since a tile of your own
    /// can hold the same actions as a built-in one), and its other rows of
    /// the Combos page are off.
    func comboMatches(_ combo: ReadyCombo) -> Bool {
        settings.matches(combo, find: findMove)
    }

    private func matches(_ move: Move) -> Bool {
        settings.matches(move)
    }

    /// Puts a tile on its row (and switches the row on).
    func applyMove(_ move: Move) {
        var s = settings
        Self.write(move, into: &s)
        settings = s
        Log.breadcrumb("Combo: \(move.row.title) → \(move.name)")
    }

    /// Switches a row on (its own setup, its last tile, or the first) or
    /// off (macOS). A row's own setup is kept while it's off.
    func setComboRow(_ row: MoveRow, on: Bool) {
        var s = settings
        if on {
            if !s.isOn(row.module) && hasBindings(row) {
                // Its gestures were only paused by the module: just resume them.
                s.modules[row.module.rawValue] = true
            } else if let saved = s.comboCustom[row.rawValue], !saved.isEmpty {
                for (key, config) in saved { s.bindings[key] = config }
                s.modules[row.module.rawValue] = true
                for config in saved.values { if let m = config.kind.module { s.modules[m.rawValue] = true } }
                s.comboCustom[row.rawValue] = nil
            } else if let move = rememberedMove(row) ?? visibleTiles(for: row).first ?? MoveCatalog.moves(for: row).first {
                Self.write(move, into: &s)
            }
            Log.breadcrumb("Combo: \(row.title) on")
        } else {
            if currentMove(row) == nil {
                // A setup of your own: keep it for when the row comes back on.
                var saved: [String: ActionConfig] = [:]
                for g in row.gestures { if let c = s.bindings[g.key] { saved[g.key] = c } }
                s.comboCustom[row.rawValue] = saved
            }
            for g in row.gestures { s.bindings[g.key] = nil }
            Log.breadcrumb("Combo: \(row.title) off")
        }
        settings = s
    }

    /// Replaces every row with a ready-made combo.
    func applyCombo(_ combo: ReadyCombo) {
        var s = settings
        Self.put(combo, into: &s, find: findMove)
        settings = s
        if let id = combo.keySet, let set = findShortcutSet(id) { applyShortcutSet(set) }
        Log.breadcrumb("Combo loaded: \(combo.name)")
    }

    /// Rows set up by hand (even while paused by their module) that a
    /// ready combo would overwrite.
    var customComboRows: [MoveRow] {
        MoveRow.main.filter { row in
            hasBindings(row) && !allTiles(for: row).contains { matches($0) }
        }
    }

    /// A combo's rows written into `s`; rows of the Combos page it doesn't
    /// have are left to macOS. Touches no saved file.
    static func put(_ combo: ReadyCombo, into s: inout Settings, find: (String) -> Move?) {
        for row in MoveRow.main {
            if let id = combo.moves[row], let move = find(id) {
                write(move, into: &s)
            } else {
                for g in row.gestures { s.bindings[g.key] = nil }
            }
            s.comboCustom[row.rawValue] = nil
        }
        // TipTap, edge swipes and force press: only when the combo has them.
        for row in MoveRow.extras {
            if let id = combo.moves[row], let move = find(id) { write(move, into: &s) }
        }
    }

    private static func write(_ move: Move, into s: inout Settings) {
        let row = move.row
        s.modules[row.module.rawValue] = true
        for g in row.gestures {
            let config = move.config(for: g)
            let kind = config.kind
            s.bindings[g.key] = kind == .macDefault ? nil : config
            // The action's own module has to be on too, or it's ignored.
            if let m = kind.module { s.modules[m.rawValue] = true }
        }
        if row == .corners {
            // A corner the move uses but that's set to Off would never
            // click: give it the usual size.
            for c in Corner.allCases where s.cornerSize(c) == .off && move.action(for: c.gesture) != .macDefault {
                s.cornerSizes[c.rawValue] = .medium
            }
        }
        s.comboChoices[row.rawValue] = move.id
    }
}
