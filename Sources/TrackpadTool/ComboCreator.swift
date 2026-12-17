import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Combo creator (Advanced)
//
// Create: every row with your current setup and all its tiles (ready-made,
// your own, imported). Pick one per row and save them as a combo; a row
// saved from your setup becomes a tile named after the combo. Every tile
// has an eye to show or hide it on Combos; tiles of your own and imported
// ones can also be deleted. My combos and Imported: the combos themselves.

enum CreatorTab: String, CaseIterable, Identifiable {
    case create, mine, imported
    var id: String { rawValue }
    var title: String {
        switch self {
        case .create: return "Create"
        case .mine: return "My combos"
        case .imported: return "Imported"
        }
    }
}

/// What's being typed: kept apart so a keystroke only redraws its field,
/// not every row and tile of the page.
final class ComboCreatorDraft: ObservableObject {
    static let shared = ComboCreatorDraft()
    @Published var name = ""
    @Published var tileName = ""
}

/// A text field bound to the draft; the only view that redraws per keystroke.
private struct DraftField: View {
    @ObservedObject private var draft = ComboCreatorDraft.shared
    let placeholder: String
    let text: ReferenceWritableKeyPath<ComboCreatorDraft, String>
    var onSubmit: () -> Void = {}

    var body: some View {
        TextField(placeholder, text: Binding(get: { draft[keyPath: text] }, set: { draft[keyPath: text] = $0 }))
            .textFieldStyle(.roundedBorder)
            .onSubmit(onSubmit)
            .onChange(of: draft[keyPath: text]) { _ in
                let state = ComboCreatorState.shared
                if state.error != nil { state.error = nil }
            }
    }
}

/// What the page shows; kept while you switch pages.
final class ComboCreatorState: ObservableObject {
    static let shared = ComboCreatorState()
    @Published var tab: CreatorTab = .create
    /// Per row what goes in the combo: "setup" (your current setup) or a tile's id.
    @Published var picks: [MoveRow: String] = [:]
    /// The Shortcuts row: "setup", a shortcut set's id, or nil.
    @Published var keyPick: String?
    /// The row whose "Save as tile" field is open ("shortcuts" for Shortcuts).
    @Published var savingRow: String?

    @Published var error: String?
    @Published var message: String?
    /// The tile whose ⓘ explanation is open.
    @Published var explained: String?

    func importFile(_ url: URL) {
        if let m = SettingsStore.shared.importCombo(from: url) {
            message = m
            if m.hasPrefix("Imported") { tab = .imported }
        }
    }

    func chooseAndImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.trackpadToolProfile]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { importFile(url) }
    }
}

struct ComboCreatorPane: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                PaneHeader(title: "Combo creator", subtitle: "Make combos of your own, and choose which tiles show on Combos.")
                Button {
                    state.chooseAndImport()
                } label: {
                    Label("Import…", systemImage: "square.and.arrow.down")
                }
                .padding(.trailing, 28)
            }
            CreatorTabBar(tab: $state.tab)
                .padding(.horizontal, 28)
                .padding(.top, 14)
            if let m = state.message {
                HStack {
                    Text(m).font(.callout)
                    Spacer()
                    Button { state.message = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                        .accessibilityLabel("Dismiss")
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
                .padding(.horizontal, 28)
                .padding(.top, 10)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch state.tab {
                    case .create: CreateTab()
                    case .mine: userTab(.mine)
                    case .imported: userTab(.imported)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { store.moveOldComboFiles() }
    }

    // MARK: My combos, Imported

    @ViewBuilder
    private func userTab(_ source: UserCombo.Source) -> some View {
        let combos = store.settings.userCombos.filter { $0.source == source }
        if combos.isEmpty {
            Text(source == .mine ? "No combos yet. Make one on the Create tab."
                                 : "Nothing imported yet. Use Import… or double-click a .tpt file.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.vertical, 20)
        }
        ForEach(combos) { combo in
            ComboCard(title: combo.name,
                      detail: (source == .mine ? "Saved " : "Imported ")
                        + combo.date.formatted(date: .abbreviated, time: .omitted)
                        + (source == .imported ? (combo.createdWith.map { " · made with TrackpadTool \($0)" } ?? "") : "")
                        + (store.comboShortcutSet(combo).map { " · shortcuts: \($0.name)" } ?? ""),
                      moves: store.comboMoves(combo),
                      onExport: { export(combo) },
                      onDelete: { delete(combo) })
        }
    }

    private func export(_ combo: UserCombo) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.trackpadToolProfile]
        panel.nameFieldStringValue = "\(combo.name).tpt"
        if panel.runModal() == .OK, let url = panel.url {
            state.message = store.exportCombo(combo, to: url)
        }
    }

    private func delete(_ combo: UserCombo) {
        let alert = NSAlert()
        alert.messageText = "Delete “\(combo.name)”?"
        alert.informativeText = "Its tiles disappear from Combos. This can’t be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.deleteCombo(combo)
    }
}

/// The tabs, with the one you're on clearly marked.
private struct CreatorTabBar: View {
    @Binding var tab: CreatorTab

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(CreatorTab.allCases) { t in
                    let on = t == tab
                    Button {
                        tab = t
                    } label: {
                        Text(t.title)
                            .font(.system(size: 13, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.accentColor : Color.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(UnevenRoundedRectangleShape(radius: 8)
                                .fill(on ? Color.accentColor.opacity(0.14) : Color.clear))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(on ? Color.accentColor : Color.clear).frame(height: 3)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer()
            }
            Divider()
        }
    }
}

/// A rectangle with only its top corners rounded (macOS 13 has no
/// UnevenRoundedRectangle).
private struct UnevenRoundedRectangleShape: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        p.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Create

private struct CreateTab: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared

    var body: some View {
        let picked = MoveRow.allCases.filter { pickName($0) != nil }.count + (keyPickName != nil ? 1 : 0)
        VStack(alignment: .leading, spacing: 12) {
            // The combo: its name, what's picked per row, and Save.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                    DraftField(placeholder: "Combo name, like My work setup", text: \.name)
                    Text("\(picked) of \(MoveRow.allCases.count + 1) rows")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize()
                    Button("Save combo") { save() }
                        .keyboardShortcut(.defaultAction)
                }
                FlowChips(items: MoveRow.allCases.map { row in
                    (text: "\(row.title) · \(pickName(row) ?? "none")", on: pickName(row) != nil)
                } + [(text: "Shortcuts · \(keyPickName ?? "none")", on: keyPickName != nil)])
                if let e = state.error {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.15)))
            Text("Pick one tile per row for the combo. Your setup is saved as a new tile with the combo's name, or on its own with Save as tile. The eye shows or hides a tile in Load a set and on Combos; tiles of your own and imported ones can be deleted.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(MoveRow.allCases) { row in
                CreateRow(row: row)
            }
            ShortcutsCreateRow()
        }
    }

    private var keyPickName: String? {
        guard let pick = state.keyPick else { return nil }
        if pick == "setup" { return store.currentKeys.isEmpty ? nil : "Your setup" }
        return store.findShortcutSet(pick)?.name
    }

    /// What's picked for a row, by name, or nil.
    private func pickName(_ row: MoveRow) -> String? {
        guard let pick = state.picks[row] else { return nil }
        if pick == "setup" { return store.comboRowIsOn(row) ? "Your setup" : nil }
        return store.findMove(pick)?.name
    }

    private func save() {
        let draft = ComboCreatorDraft.shared
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { state.error = "Enter a name first."; return }
        guard MoveRow.allCases.contains(where: { pickName($0) != nil }) || keyPickName != nil else {
            state.error = "Pick a tile in at least one row."
            return
        }
        guard let combo = store.saveCombo(named: name, picks: state.picks, keyPick: state.keyPick) else {
            state.error = "Nothing to save in the rows you picked."
            return
        }
        draft.name = ""
        state.picks = [:]
        state.keyPick = nil
        state.error = nil
        state.message = "Saved “\(combo.name)”."
            + (combo.tiles.isEmpty && combo.keys == nil ? "" : " Your setup is now a set with that name.")
        state.tab = .mine
    }
}

/// Small chips that wrap: what's picked per row.
private struct FlowChips: View {
    let items: [(text: String, on: Bool)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 6, alignment: .leading)],
                  alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Text(item.text)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .foregroundStyle(item.on ? Color.accentColor : Color.secondary)
                    .background(Capsule().fill(item.on ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06)))
            }
        }
    }
}

/// One row: its gesture picture, your setup as the first tile (with a
/// dashed edge), then every tile of the row. Click one to pick it for the
/// combo; click again to unpick.
private struct CreateRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let row: MoveRow

    var body: some View {
        let on = store.comboRowIsOn(row)
        let current = store.currentMove(row)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(row.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("Pick one for the combo").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 14) {
                GestureArt(row: row, muted: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(width: 80, height: 66)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.07)))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        setupTile(on: on, current: current)
                        ForEach(store.allTiles(for: row)) { move in
                            PickTile(move: move, picked: state.picks[row] == move.id) { toggle(move.id) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }

    private func toggle(_ pick: String) {
        if state.error != nil { state.error = nil }
        if state.picks[row] == pick { state.picks[row] = nil } else { state.picks[row] = pick }
    }

    private func setupTile(on: Bool, current: Move?) -> some View {
        let picked = on && state.picks[row] == "setup"
        return Button {
            guard on else { return }
            toggle("setup")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14))
                    .foregroundStyle(picked ? Color.accentColor : Color.secondary)
                Text("Your setup").font(.system(size: 12, weight: .semibold))
                ForEach(Array((on ? store.setupLines(row) : ["off · macOS as usual"]).prefix(3).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                if on, let m = current {
                    Text("same as \(m.name)").font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
                }
                if on { Spacer().frame(height: 22) }
            }
            .padding(9)
            .frame(width: 140, alignment: .topLeading)
            .frame(minHeight: 86, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(picked ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(picked ? Color.accentColor : Color.secondary.opacity(0.5),
                              style: StrokeStyle(lineWidth: picked ? 2 : 1.2, dash: picked ? [] : [4, 3])))
            .overlay(alignment: .bottomTrailing) { pickMark(picked).opacity(on ? 1 : 0) }
            .opacity(on ? 1 : 0.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Outside the tile's own button, so it gets its own clicks.
        .overlay(alignment: .bottomLeading) {
            if on {
                SaveAsTileButton(key: row.rawValue, title: row.title) { name in
                    store.saveTile(row, named: name) != nil
                }
                .padding(.leading, 9).padding(.bottom, 7)
            }
        }
        .help(on ? "Your current setup: saved as a new tile with the combo's name"
                 : "This row is off on Combos: switch it on to save your setup")
        .accessibilityLabel("Your setup")
        .accessibilityValue(picked ? "Picked" : "Not picked")
    }
}

/// "Save as tile" on Your setup: a small field for a name, then the setup
/// is a tile (or shortcut set) of your own.
private struct SaveAsTileButton: View {
    @ObservedObject private var state = ComboCreatorState.shared
    let key: String
    let title: String
    /// Saves with the name; false when there was nothing to save.
    let save: (String) -> Bool

    var body: some View {
        let open = state.savingRow == key
        Button {
            ComboCreatorDraft.shared.tileName = ""
            state.savingRow = key
        } label: {
            Label("Save as tile", systemImage: "square.and.arrow.down")
                .font(.system(size: 10.5))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor.opacity(0.5)))
                .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .help("Save your \(title.lowercased()) setup as a tile of your own")
        .popover(isPresented: Binding(
            get: { open },
            set: { if !$0 && state.savingRow == key { state.savingRow = nil } }
        ), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Save your \(title.lowercased()) setup as a tile").font(.callout)
                DraftField(placeholder: "Name, like My tabs", text: \.tileName, onSubmit: commit)
                    .frame(width: 220)
                HStack {
                    Spacer()
                    Button("Cancel") { state.savingRow = nil }
                    Button("Save", action: commit).keyboardShortcut(.defaultAction)
                }
            }
            .padding(12)
        }
    }

    private func commit() {
        let name = ComboCreatorDraft.shared.tileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if save(name) {
            state.message = "Saved “\(name)”: it's with the sets of \(title)."
        }
        state.savingRow = nil
    }
}

/// The Shortcuts row: your keyboard shortcuts as the first tile, then the
/// shortcut sets (built in, yours, imported).
private struct ShortcutsCreateRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared

    var body: some View {
        let keys = store.currentKeys
        let on = !keys.isEmpty
        let picked = on && state.keyPick == "setup"
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Shortcuts").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("Pick one for the combo").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "command")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .frame(width: 80, height: 66)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.07)))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            guard on else { return }
                            toggle("setup")
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 14))
                                    .foregroundStyle(picked ? Color.accentColor : Color.secondary)
                                Text("Your setup").font(.system(size: 12, weight: .semibold))
                                ForEach(Array((on ? Array(ShortcutSet(id: "", name: "", summary: "", symbol: "", bindings: keys).lines.prefix(3))
                                           : ["no shortcuts yet"]).enumerated()), id: \.offset) { _, line in
                                    Text(line).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                if on { Spacer().frame(height: 22) }
                            }
                            .padding(9)
                            .frame(width: 140, alignment: .topLeading)
                            .frame(minHeight: 86, alignment: .topLeading)
                            .background(RoundedRectangle(cornerRadius: 10)
                                .fill(picked ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04)))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(picked ? Color.accentColor : Color.secondary.opacity(0.5),
                                              style: StrokeStyle(lineWidth: picked ? 2 : 1.2, dash: picked ? [] : [4, 3])))
                            .overlay(alignment: .bottomTrailing) { pickMark(picked).opacity(on ? 1 : 0) }
                            .opacity(on ? 1 : 0.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottomLeading) {
                            if on {
                                SaveAsTileButton(key: ShortcutCatalog.shortcutsKey, title: "Shortcuts") { name in
                                    store.saveShortcutSet(named: name) != nil
                                }
                                .padding(.leading, 9).padding(.bottom, 7)
                            }
                        }
                        .help(on ? "Your current shortcuts: saved as a set with the combo's name"
                                 : "Add shortcuts on the Shortcuts page to save them")
                        ForEach(store.allShortcutSets()) { set in
                            ShortcutSetTile(set: set, picked: state.keyPick == set.id) { toggle(set.id) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }

    private func toggle(_ pick: String) {
        if state.error != nil { state.error = nil }
        state.keyPick = state.keyPick == pick ? nil : pick
    }
}

/// A shortcut set on Combo creator: pick it, show or hide it in "Load a
/// set", and delete it when it's yours or imported.
private struct ShortcutSetTile: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let set: ShortcutSet
    let picked: Bool
    let onPick: () -> Void

    var body: some View {
        let hidden = store.isHidden(set.id)
        let own = set.comboID != nil
        Button(action: onPick) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: set.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(picked ? Color.accentColor : Color.secondary)
                Text(set.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                ForEach(Array(set.lines.prefix(2).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                if own {
                    Text(set.source == .imported ? "Imported" : "Yours")
                        .font(.system(size: 9.5))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(9)
            .padding(.top, 14)
            .frame(width: 140, alignment: .topLeading)
            .frame(minHeight: 86, alignment: .topLeading)
            .opacity(hidden ? 0.45 : 1)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(picked ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor).opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(picked ? Color.accentColor : Color.primary.opacity(0.15),
                              style: StrokeStyle(lineWidth: picked ? 2 : 1, dash: own && !picked ? [5, 3] : [])))
            .overlay(alignment: .bottomTrailing) { pickMark(picked) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 2) {
                if own {
                    smallButton("trash", tint: .red, help: "Delete this set") { delete() }
                }
                smallButton(hidden ? "eye.slash" : "eye", tint: hidden ? .secondary : .accentColor,
                            help: hidden ? "Hidden in Load a set: click to show" : "Shown in Load a set: click to hide") {
                    store.setHidden([set.id], !hidden)
                }
            }
            .padding(3)
        }
        .help(set.lines.joined(separator: "\n"))
        .accessibilityValue(picked ? "Picked" : "Not picked")
    }

    private func smallButton(_ symbol: String, tint: Color, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func delete() {
        let alert = NSAlert()
        alert.messageText = "Delete the shortcut set “\(set.name)”?"
        alert.informativeText = "Your current shortcuts stay as they are. This can’t be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if state.keyPick == set.id { state.keyPick = nil }
        store.deleteShortcutSet(set)
    }
}

/// The round mark in a tile's corner: picked for the combo or not.
private func pickMark(_ picked: Bool) -> some View {
    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
        .font(.system(size: 14))
        .foregroundStyle(picked ? Color.accentColor : Color.secondary.opacity(0.6))
        .padding(6)
}

/// A tile on Combo creator: click to pick it for the combo; ⓘ, an eye to
/// show or hide it on Combos, and for tiles of your own or imported a bin.
private struct PickTile: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let move: Move
    let picked: Bool
    let onPick: () -> Void

    var body: some View {
        let hidden = store.isHidden(move.id)
        let explaining = state.explained == move.id
        let own = store.canDelete(move)
        Button(action: onPick) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: move.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(picked ? Color.accentColor : Color.secondary)
                Text(move.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(move.summary).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                if own {
                    Text(move.summary == "imported" ? "Imported" : "Yours")
                        .font(.system(size: 9.5))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(9)
            .padding(.top, 14)
            .frame(width: 140, alignment: .topLeading)
            .frame(minHeight: 86, alignment: .topLeading)
            .opacity(hidden ? 0.45 : 1)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(picked ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor).opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(picked ? Color.accentColor : Color.primary.opacity(0.15),
                              style: StrokeStyle(lineWidth: picked ? 2 : 1, dash: own && !picked ? [5, 3] : [])))
            .overlay(alignment: .bottomTrailing) { pickMark(picked) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 2) {
                if own {
                    iconButton("trash", tint: .red, help: "Delete this tile") { delete() }
                }
                iconButton(hidden ? "eye.slash" : "eye", tint: hidden ? .secondary : .accentColor,
                           help: hidden ? "Hidden on Combos: click to show" : "Shown on Combos: click to hide") {
                    store.setHidden([move.id], !hidden)
                }
            }
            .padding(3)
        }
        .overlay(alignment: .topLeading) {
            iconButton("info", tint: explaining ? .accentColor : .secondary, help: "What this tile does") {
                if !explaining { state.explained = move.id }
            }
            .padding(3)
            .popover(isPresented: Binding(
                get: { explaining },
                set: { open in if !open && state.explained == move.id { state.explained = nil } }
            ), arrowEdge: .bottom) {
                MoveExplanation(row: move.row, move: move)
                    .environmentObject(store)
            }
        }
        .help(move.summary)
        .accessibilityValue(picked ? "Picked" : "Not picked")
    }

    private func iconButton(_ symbol: String, tint: Color, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func delete() {
        let alert = NSAlert()
        alert.messageText = "Delete the tile “\(move.name)”?"
        alert.informativeText = "It disappears from \(move.row.title) on Combos. This can’t be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for (row, id) in state.picks where id == move.id { state.picks[row] = nil }
        store.deleteTile(move)
    }
}

// MARK: - Cards and tiles

/// A combo: its name, its tiles with eyes, and what you can do with it.
private struct ComboCard: View {
    @EnvironmentObject var store: SettingsStore
    let title: String
    let detail: String?
    let moves: [Move]
    let onExport: (() -> Void)?
    let onDelete: (() -> Void)?

    var body: some View {
        let ids = moves.map(\.id)
        let allHidden = !ids.isEmpty && ids.allSatisfy(store.isHidden)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 14, weight: .semibold))
                if let d = detail {
                    Text(d).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.setHidden(ids, !allHidden)
                } label: {
                    Label(allHidden ? "Show all" : "Hide all", systemImage: allHidden ? "eye" : "eye.slash")
                }
                .help(allHidden ? "Show these tiles on Combos" : "Hide these tiles from Combos")
                if let onExport = onExport {
                    Button(action: onExport) { Image(systemName: "square.and.arrow.up") }
                        .help("Export to a .tpt file to share")
                        .accessibilityLabel("Export")
                }
                if let onDelete = onDelete {
                    Button(action: onDelete) { Image(systemName: "trash").foregroundStyle(.red) }
                        .help("Delete this combo")
                        .accessibilityLabel("Delete")
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 140), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(moves) { move in
                    // Keyed per card: two combos can hold the same tile.
                    ManagedTile(move: move, key: "\(title)|\(move.id)")
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
    }
}

/// A tile with ⓘ (what it does) and an eye: open = shown on Combos,
/// crossed out = hidden.
private struct ManagedTile: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let move: Move
    /// Which ⓘ is open: the card and the tile.
    let key: String

    var body: some View {
        let hidden = store.isHidden(move.id)
        let explaining = state.explained == key
        VStack(spacing: 3) {
            GestureArt(row: move.row, muted: true)
                .frame(height: 44)
            Text(move.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(move.row.title).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
        .opacity(hidden ? 0.4 : 1)
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color.primary.opacity(hidden ? 0.3 : 0.15), style: StrokeStyle(lineWidth: 1, dash: hidden ? [4, 3] : [])))
        .overlay(alignment: .topTrailing) {
            Button {
                store.setHidden([move.id], !hidden)
            } label: {
                Image(systemName: hidden ? "eye.slash" : "eye")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hidden ? Color.secondary : Color.accentColor)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(hidden ? Color.primary.opacity(0.08) : Color.accentColor.opacity(0.15)))
            }
            .buttonStyle(.plain)
            .padding(4)
            .help(hidden ? "Hidden on Combos: click to show" : "Shown on Combos: click to hide")
            .accessibilityLabel(hidden ? "Show on Combos" : "Hide from Combos")
        }
        .overlay(alignment: .topLeading) {
            Button {
                if !explaining { state.explained = key }
            } label: {
                Image(systemName: "info")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(explaining ? Color.white : Color.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(explaining ? Color.accentColor : Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .padding(4)
            .help("What this tile does")
            .accessibilityLabel("What this tile does")
            .popover(isPresented: Binding(
                get: { explaining },
                set: { open in if !open && state.explained == key { state.explained = nil } }
            ), arrowEdge: .bottom) {
                MoveExplanation(row: move.row, move: move)
                    .environmentObject(store)
            }
        }
        .help(move.summary)
    }
}
