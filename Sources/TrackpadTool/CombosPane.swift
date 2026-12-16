import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Which row's explanation is open; kept while you switch pages.
final class CombosPageState: ObservableObject {
    static let shared = CombosPageState()
    @Published var explained: MoveRow?
    /// Advanced mode: rows whose list of gestures is folded away.
    @Published var collapsed: Set<MoveRow> = []
}

/// The main page: one row per kind of gesture, one tile (move) per row.
struct CombosPane: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var status: StatusWatcher
    @ObservedObject var nav: NavigationModel
    @ObservedObject private var page = CombosPageState.shared
    @StateObject private var conflicts = ConflictChecker()

    private var advanced: Bool { store.settings.advancedMode }
    private var perAppEditable: Bool { advanced && store.isOn(.perAppGestures) }
    /// The app being edited in Advanced mode, or nil for all apps.
    private var app: String? {
        guard perAppEditable, let id = nav.app, store.settings.apps[id] != nil else { return nil }
        return id
    }

    /// Gesture groups that have no row of tiles (TipTap, edge swipes, force
    /// press): set one by one, in Advanced mode only.
    private var extraGroups: [GestureGroup] {
        let inRows = Set(MoveRow.allCases.flatMap(\.gestures))
        return GestureGroup.allCases.filter { group in
            store.showsGroup(group) && group.gestures.contains { !inRows.contains($0) }
        }
    }

    @ViewBuilder
    private var moreGestures: some View {
        let inRows = Set(MoveRow.allCases.flatMap(\.gestures))
        let groups = extraGroups
        if !groups.isEmpty {
            Text("More gestures").font(.system(size: 15, weight: .semibold)).padding(.top, 6)
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        GestureArt(group.gestures.first(where: { !inRows.contains($0) }) ?? group.gestures[0], muted: true)
                            .frame(width: 34, height: 22)
                        Text(group.title).font(.system(size: 13, weight: .semibold))
                    }
                    GestureList(gestures: group.gestures.filter { !inRows.contains($0) }, app: app)
                }
            }
        }
    }

    var body: some View {
        let issues = conflicts.issues(store: store)
        VStack(spacing: 0) {
            PaneHeader(title: "Combos",
                       subtitle: "Choose what your trackpad does: one tile per row. Click ⓘ on a tile to see what it does.")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !status.accessibilityTrusted {
                        notice(symbol: "lock.trianglebadge.exclamationmark",
                               text: "TrackpadTool needs Accessibility permission before your combo can move windows or press keys.",
                               button: "Allow…") {
                            AX.requestTrust()
                            ConflictChecker.openAccessibilitySettings()
                        }
                    }
                    if !issues.isEmpty {
                        notice(symbol: "exclamationmark.triangle.fill",
                               text: issues.joined(separator: "\n"),
                               button: "Open Trackpad settings") {
                            ConflictChecker.openTrackpadSettings()
                        }
                    }
                    HStack {
                        Text("Your combo").font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Menu("Load a combo") {
                            ForEach(MoveCatalog.combos) { combo in
                                Button(combo.name) { load(combo) }
                            }
                            if !store.settings.myCombos.isEmpty {
                                Divider()
                                ForEach(store.settings.myCombos) { combo in
                                    Button(combo.name) { load(combo.asReady) }
                                }
                            }
                        }
                        .fixedSize()
                    }
                    if advanced && perAppEditable {
                        GestureScopeBar(nav: nav, app: app)
                    }
                    VStack(spacing: 0) {
                        ForEach(MoveRow.allCases) { row in
                            ComboRowView(row: row, app: app)
                            if row != MoveRow.allCases.last { Divider() }
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
                    if advanced {
                        moreGestures
                    }
                    Text(advanced
                         ? "A row that's off leaves those gestures to macOS. Under each row you can set every gesture yourself; the row then shows “Custom”."
                         : "A row that's off leaves those gestures to macOS. Want to set every gesture yourself? Turn on Advanced mode in General.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { conflicts.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            conflicts.refresh()
        }
    }

    private func notice(symbol: String, text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.orange)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(button, action: action)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.08)))
    }

    private func load(_ combo: ReadyCombo) {
        page.explained = nil
        let custom = store.customComboRows
        if !custom.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Load “\(combo.name)”?"
            alert.informativeText = "This replaces your changes in: \(custom.map { $0.title }.joined(separator: ", "))."
            alert.addButton(withTitle: "Load")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        store.applyCombo(combo)
        GlassHUD.shared.show(symbol: "square.grid.3x2", text: "Combo “\(combo.name)” loaded")
    }
}

/// One row: the switch on the left, then the title with its tiles.
private struct ComboRowView: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var page = CombosPageState.shared
    let row: MoveRow
    /// Advanced mode: the app whose gestures the list below edits (nil = all apps).
    var app: String? = nil

    var body: some View {
        let on = store.comboRowIsOn(row)
        let current = store.currentMove(row)
        let chosen = on ? current : store.rememberedMove(row)
        let custom = on && current == nil
        let moves = store.visibleTiles(for: row, keeping: chosen?.id)
        VStack(alignment: .leading, spacing: 8) {
            Text(row.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Color.primary : Color.secondary)
            HStack(alignment: .center, spacing: 16) {
                RowSwitch(row: row, on: on) { value in
                    if !value && page.explained == row { page.explained = nil }
                    store.setComboRow(row, on: value)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Advanced mode: Custom always first, your own setup.
                        if advanced {
                            customTile(selected: custom, on: on)
                        }
                        ForEach(moves) { move in
                            tile(move: move, selected: chosen?.id == move.id, on: on)
                        }
                        if custom && !advanced {
                            tile(move: nil, selected: true, on: on)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .opacity(on ? 1 : 0.45)
            }
            if let note = store.overrideNote(row) {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if on, let m = current, store.ignoredActions(m) {
                Label("Some of these actions are switched off. Choose the tile again to switch them on.", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            // Advanced mode: every gesture of the row, set one by one (was the
            // Gestures page).
            if advanced {
                let open = !page.collapsed.contains(row)
                HStack(spacing: 14) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if open { page.collapsed.insert(row) } else { page.collapsed.remove(row) }
                        }
                    } label: {
                        Label(open ? "Hide gestures" : "Show gestures",
                              systemImage: open ? "chevron.down" : "chevron.right")
                    }
                    .buttonStyle(.borderless)
                    if custom && app == nil {
                        Button {
                            saveAsTile()
                        } label: {
                            Label("Save as tile…", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.borderless)
                        .help("Keep this setup as a tile of your own, with a name")
                    }
                }
                .font(.caption)
                .padding(.leading, 108)
                if open {
                    GestureList(gestures: row.gestures, app: app)
                        .padding(.leading, 108)
                }
            }
        }
        .padding(.vertical, 12)
    }

    private var advanced: Bool { store.settings.advancedMode }

    /// The Custom tile: your own setup. Chosen when the row matches no tile;
    /// otherwise it brings your last own setup back, or opens the list.
    @ViewBuilder
    private func customTile(selected: Bool, on: Bool) -> some View {
        if selected {
            tile(move: nil, selected: true, on: on)
        } else {
            MoveTile(name: "Custom", summary: store.customSetup(row) == nil ? "set it below" : "your own setup",
                     symbol: "slider.horizontal.3", selected: false, explaining: false,
                     onTap: {
                         page.explained = nil
                         if store.customSetup(row) != nil {
                             store.applyCustom(row)
                         } else {
                             withAnimation(.easeInOut(duration: 0.2)) { _ = page.collapsed.remove(row) }
                         }
                     },
                     onInfo: {})
                .opacity(store.customSetup(row) == nil ? 0.6 : 1)
        }
    }

    /// Asks for a name and saves the row's setup as a tile of your own.
    private func saveAsTile() {
        let alert = NSAlert()
        alert.messageText = "Save as tile"
        alert.informativeText = "The tile shows up in \(row.title.lowercased()) and in Combo creator › Tiles."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Name, like Office swipes"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        store.saveTile(row, named: name.isEmpty ? "My \(row.title.lowercased())" : name)
    }

    private func tile(move: Move?, selected: Bool, on: Bool) -> some View {
        let explaining = on && selected && page.explained == row
        return MoveTile(name: move?.name ?? "Custom",
                        summary: move?.summary ?? "your own setup",
                        symbol: move?.symbol ?? "slider.horizontal.3",
                        selected: selected, explaining: explaining,
                        onTap: {
                            if selected && on {
                                // Open only: a click outside closes it.
                                if page.explained != row { page.explained = row }
                            } else if let m = move {
                                // Also switches an off row on.
                                page.explained = nil
                                store.applyMove(m)
                            }
                        },
                        onInfo: { if page.explained != row { page.explained = row } })
        .popover(isPresented: Binding(
            get: { explaining },
            set: { open in if !open && page.explained == row { page.explained = nil } }
        ), arrowEdge: .bottom) {
            MoveExplanation(row: row, move: move)
                .environmentObject(store)
        }
    }
}

/// The row's on/off button: a picture of the gesture with a green check
/// in its corner while TrackpadTool handles it. Styled apart from the tiles
/// (grey fill, rounder, green instead of blue).
private struct RowSwitch: View {
    let row: MoveRow
    let on: Bool
    let set: (Bool) -> Void

    var body: some View {
        Button {
            set(!on)
        } label: {
            ZStack(alignment: .topTrailing) {
                GestureArt(row: row, muted: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(width: 92, height: 66)
                    .opacity(on ? 1 : 0.4)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(on ? Color.primary.opacity(0.07) : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(on ? Color.green.opacity(0.75) : Color.secondary.opacity(0.4),
                                      style: StrokeStyle(lineWidth: on ? 1.5 : 1, dash: on ? [] : [4, 3])))
                ZStack {
                    Circle().fill(on ? Color.green : Color(nsColor: .windowBackgroundColor))
                    Circle().strokeBorder(on ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 1)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .opacity(on ? 1 : 0)
                }
                .frame(width: 20, height: 20)
                .offset(x: 6, y: -6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "On: click to leave these gestures to macOS" : "Off: click to let TrackpadTool handle these gestures")
        .accessibilityLabel(row.title)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// A tile. Chosen = accent border with ⓘ; explaining = also a light fill.
private struct MoveTile: View {
    let name: String
    let summary: String
    let symbol: String
    let selected: Bool
    let explaining: Bool
    let onTap: () -> Void
    let onInfo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top) {
                Image(systemName: symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                Spacer(minLength: 4)
                if selected {
                    Button(action: onInfo) {
                        Image(systemName: "info.circle").font(.system(size: 13))
                    }
                    .buttonStyle(.borderless)
                    .help("What does this tile do?")
                }
            }
            Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(8)
        .frame(width: 124, height: 74, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(explaining ? Color.accentColor.opacity(0.14) : Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: selected ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture(perform: onTap)
    }
}

/// The ⓘ popover: a small trackpad, why you'd want it, and what each
/// gesture does.
struct MoveExplanation: View {
    @EnvironmentObject var store: SettingsStore
    let row: MoveRow
    /// nil = the row was changed by hand: explain what's set now.
    let move: Move?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: move?.symbol ?? "slider.horizontal.3").foregroundStyle(Color.accentColor)
                Text(move?.name ?? "Custom").font(.system(size: 14, weight: .semibold))
            }
            Text(row.title).font(.caption).foregroundStyle(.secondary)
            GestureArt(row: row)
                .frame(width: 190, height: 118)
                .frame(maxWidth: .infinity)
            Text(move?.why ?? "Your own setup. Pick a tile to use a ready-made move instead.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(row.gestures) { g in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.direction(g)).foregroundStyle(.secondary).frame(width: 86, alignment: .leading)
                        Text(actionTitle(g)).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12))
                }
            }
            if move == nil || store.currentMove(row)?.id == move?.id {
                Text("Try it now on your trackpad.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func actionTitle(_ g: Gesture) -> String {
        let config = move?.config(for: g) ?? store.settings.bindings[g.key] ?? .macDefault
        switch config.kind {
        case .macDefault: return "What macOS does"
        case .keyboardShortcut: return config.shortcut.map { "Shortcut \($0.display)" } ?? "Keyboard shortcut"
        case .openApp: return "Open " + (config.resolvedAppURL?.deletingPathExtension().lastPathComponent ?? "an app")
        default: return config.kind.title.replacingOccurrences(of: "…", with: "")
        }
    }
}

/// Every gesture of a row or group with its action menu, as on the old
/// Gestures page; shown under the rows in Advanced mode.
struct GestureList: View {
    let gestures: [Gesture]
    let app: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(gestures.enumerated()), id: \.element.id) { index, gesture in
                if index > 0 { Divider() }
                GestureRow(gesture: gesture, app: app, compact: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.06)))
    }
}

/// "Gestures for": all apps, or one app's own setup (Advanced mode).
struct GestureScopeBar: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var nav: NavigationModel
    let app: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Picker("Gestures for", selection: Binding(
                    get: { app ?? "" },
                    set: { value in
                        if value == "+add" {
                            DispatchQueue.main.async { chooseApp() }
                        } else {
                            nav.app = value.isEmpty ? nil : value
                        }
                    }
                )) {
                    Text("All apps").tag("")
                    if !store.sortedApps.isEmpty { Divider() }
                    ForEach(store.sortedApps) { entry in
                        Text(AppPresence.isInstalled(entry.id) ? entry.profile.name
                             : "\(entry.profile.name) (waiting until installed)").tag(entry.id)
                    }
                    Divider()
                    Text("Add an app…").tag("+add")
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 320)
                if let app = app {
                    Button("Remove this app") {
                        store.removeApp(app)
                        nav.app = nil
                    }
                }
                Spacer()
            }
            if let app = app, let name = store.settings.apps[app]?.name {
                Text("The lists under the rows now apply only in \(name); the tiles stay your all-apps setup.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        if panel.runModal() == .OK, let url = panel.url, let id = store.addApp(at: url) {
            nav.app = id
        }
    }
}
