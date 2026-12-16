import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Combo creator (Advanced)
//
// Tiles: every tile per row (ready-made, your own, imported), with ⓘ and an
// eye to show or hide it on Combos; your own and imported ones can be
// exported and deleted. You make a tile on the Combos page ("Save as tile").
// Combos: a combo is a set of tiles, one per row. Make one with "New combo",
// use it, export it, delete your own. Import… brings in a .tpt file as tiles
// plus a combo.

enum CreatorTab: String, CaseIterable, Identifiable {
    case tiles, combos
    var id: String { rawValue }
    var title: String { self == .tiles ? "Tiles" : "Combos" }
}

/// What the page shows; kept while you switch pages.
final class ComboCreatorState: ObservableObject {
    static let shared = ComboCreatorState()
    @Published var tab: CreatorTab = .tiles
    @Published var message: String?
    /// The tile whose ⓘ explanation is open.
    @Published var explained: String?
    /// "New combo" is open.
    @Published var making = false
    @Published var newName = ""
    /// Row → chosen tile's move id; missing = off.
    @Published var newPicks: [MoveRow: String] = [:]
    @Published var error: String?

    func importFile(_ url: URL) {
        if let m = SettingsStore.shared.importCombo(from: url) {
            message = m
            if m.hasPrefix("Imported") { tab = .combos }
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
                PaneHeader(title: "Combo creator", subtitle: "Your tiles and combos. A combo is a set of tiles, one per row.")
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
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
                .padding(.horizontal, 28)
                .padding(.top, 10)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch state.tab {
                    case .tiles: tilesTab
                    case .combos: CombosTab()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear {
            store.moveOldComboFiles()
            store.migrateUserCombos()
        }
    }

    // MARK: Tiles

    private var tilesTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("A tile is one row's setup. Make your own on the Combos page: change a row's gestures, then “Save as tile”.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(MoveRow.allCases) { row in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        GestureArt(row: row, muted: true).frame(width: 40, height: 26)
                        Text(row.title).font(.system(size: 14, weight: .semibold))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 10)],
                              alignment: .leading, spacing: 10) {
                        ForEach(store.allTiles(for: row)) { move in
                            ManagedTile(move: move, tile: store.userTile(move.id))
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
            }
        }
    }
}

// MARK: - Combos tab

private struct CombosTab: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("A combo is a set of tiles, one per row. It shows in “Load a combo” and in the menu bar.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if !state.making {
                    Button {
                        startNew()
                    } label: {
                        Label("New combo", systemImage: "plus")
                    }
                }
            }
            if state.making { editor }
            ForEach(MoveCatalog.combos) { combo in
                ComboCardView(combo: combo, label: "predefined", saved: nil)
            }
            ForEach(store.settings.myCombos) { combo in
                ComboCardView(combo: combo.asReady,
                              label: combo.source == .imported ? "imported" : nil, saved: combo)
            }
        }
    }

    /// Starts from what's set now: per row its current tile.
    private func startNew() {
        var picks: [MoveRow: String] = [:]
        for row in MoveRow.allCases where store.comboRowIsOn(row) {
            if let m = store.currentMove(row) { picks[row] = m.id }
        }
        state.newPicks = picks
        state.newName = ""
        state.error = nil
        state.making = true
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Combo name, like My workday", text: $state.newName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                Button("Save combo") { save() }
                    .keyboardShortcut(.defaultAction)
                Button("Cancel") { state.making = false }
            }
            if let e = state.error {
                Text(e).font(.caption).foregroundStyle(.red)
            }
            ForEach(MoveRow.allCases) { row in
                HStack(spacing: 10) {
                    GestureArt(row: row, muted: true).frame(width: 34, height: 22)
                    Text(row.title).frame(width: 150, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { state.newPicks[row] ?? "" },
                        set: { state.newPicks[row] = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("Off").tag("")
                        Divider()
                        ForEach(store.allTiles(for: row)) { move in
                            Text(move.name).tag(move.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
            }
            if MoveRow.allCases.contains(where: { store.comboRowIsOn($0) && store.currentMove($0) == nil }) {
                Text("Rows on “Custom” aren't tiles yet: save them with “Save as tile” on the Combos page to use them here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor.opacity(0.5)))
    }

    private func save() {
        let name = state.newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { state.error = "Enter a name first."; return }
        guard !state.newPicks.isEmpty else { state.error = "Pick a tile for at least one row."; return }
        let combo = store.saveCombo(named: name, picks: state.newPicks)
        state.making = false
        state.message = "Saved combo “\(combo.name)”."
    }
}

/// A combo: its name, a chip per row with the tile it uses, and what you can do.
private struct ComboCardView: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let combo: ReadyCombo
    let label: String?
    let saved: SavedCombo?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(combo.name).font(.system(size: 14, weight: .semibold))
                if let l = label {
                    Text(l).font(.caption2)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Spacer()
                Button("Use") { use() }
                    .help("Load this combo now")
                Button { export() } label: { Image(systemName: "square.and.arrow.up") }
                    .help("Export to a .tpt file to share")
                    .accessibilityLabel("Export")
                if let s = saved {
                    Button { delete(s) } label: { Image(systemName: "trash").foregroundStyle(.red) }
                        .help("Delete this combo (its tiles stay)")
                        .accessibilityLabel("Delete")
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(MoveRow.allCases) { row in
                    let move = combo.moves[row].flatMap(store.findMove)
                    HStack(spacing: 6) {
                        GestureArt(row: row, muted: move == nil).frame(width: 30, height: 20)
                        Text(move?.name ?? "Off").font(.system(size: 12))
                            .foregroundStyle(move == nil ? Color.secondary : Color.primary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                    .help(row.title)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
    }

    private func use() {
        let custom = store.customComboRows
        if !custom.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Load “\(combo.name)”?"
            alert.informativeText = "This replaces your changes in: \(custom.map { $0.title }.joined(separator: ", ")). Your own setups stay under Custom."
            alert.addButton(withTitle: "Load")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        store.applyCombo(combo)
        state.message = "Loaded “\(combo.name)”."
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.trackpadToolProfile]
        panel.nameFieldStringValue = "\(combo.name).tpt"
        if panel.runModal() == .OK, let url = panel.url {
            state.message = store.exportCombo(combo, to: url)
        }
    }

    private func delete(_ s: SavedCombo) {
        let alert = NSAlert()
        alert.messageText = "Delete “\(s.name)”?"
        alert.informativeText = "Its tiles stay. This can’t be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.deleteCombo(s)
    }
}

// MARK: - Tab bar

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
                            .background(TopRoundedShape(radius: 8)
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
private struct TopRoundedShape: Shape {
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

// MARK: - Tile

/// A tile with ⓘ (what it does) and an eye (shown on Combos or hidden); your
/// own and imported tiles also export and delete.
private struct ManagedTile: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let move: Move
    let tile: UserTile?

    var body: some View {
        let hidden = store.isHidden(move.id)
        let explaining = state.explained == move.id
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(move.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let t = tile {
                    Text(t.source == .imported ? "imported" : "yours")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 2)
            Button {
                state.explained = explaining ? nil : move.id
            } label: {
                Image(systemName: "info.circle").foregroundStyle(explaining ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help("What this tile does")
            .popover(isPresented: Binding(
                get: { explaining },
                set: { open in if !open && state.explained == move.id { state.explained = nil } }
            ), arrowEdge: .bottom) {
                MoveExplanation(row: move.row, move: move).environmentObject(store)
            }
            Button {
                store.setHidden([move.id], !hidden)
            } label: {
                Image(systemName: hidden ? "eye.slash" : "eye")
                    .foregroundStyle(hidden ? Color.secondary : Color.accentColor)
            }
            .buttonStyle(.borderless)
            .help(hidden ? "Hidden on Combos: click to show" : "Shown on Combos: click to hide")
            .accessibilityLabel(hidden ? "Show on Combos" : "Hide from Combos")
            if let t = tile {
                Button { export() } label: { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(.borderless)
                    .help("Export this tile")
                    .accessibilityLabel("Export")
                Button { delete(t) } label: { Image(systemName: "trash").foregroundStyle(.red) }
                    .buttonStyle(.borderless)
                    .help("Delete this tile")
                    .accessibilityLabel("Delete")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .opacity(hidden ? 0.55 : 1)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .windowBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(Color.primary.opacity(hidden ? 0.3 : 0.15), style: StrokeStyle(lineWidth: 1, dash: hidden ? [4, 3] : [])))
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.trackpadToolProfile]
        panel.nameFieldStringValue = "\(move.name).tpt"
        if panel.runModal() == .OK, let url = panel.url {
            state.message = store.exportTile(move, to: url)
        }
    }

    private func delete(_ t: UserTile) {
        let used = store.combos(using: t.moveID)
        let alert = NSAlert()
        alert.messageText = "Delete “\(t.name)”?"
        alert.informativeText = used.isEmpty
            ? "This can’t be undone."
            : "It's used in \(used.joined(separator: ", ")); that row of those combos will be off. This can’t be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.deleteTile(t)
    }
}
