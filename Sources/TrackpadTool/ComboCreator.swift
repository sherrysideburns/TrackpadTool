import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Combo creator (Advanced)
//
// Create: pick rows of your current setup and save them as a combo; each
// row becomes a tile on Combos. Ready-made, My combos and Imported: every
// tile with an eye to show or hide it on Combos; your own and imported
// combos can be exported and deleted.

enum CreatorTab: String, CaseIterable, Identifiable {
    case create, ready, mine, imported
    var id: String { rawValue }
    var title: String {
        switch self {
        case .create: return "Create"
        case .ready: return "Ready-made"
        case .mine: return "My combos"
        case .imported: return "Imported"
        }
    }
}

/// What the page shows; kept while you switch pages.
final class ComboCreatorState: ObservableObject {
    static let shared = ComboCreatorState()
    @Published var tab: CreatorTab = .create
    @Published var selection: Set<MoveRow> = []
    @Published var name = ""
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
                    case .ready: readyTab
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

    // MARK: Ready-made

    private var readyTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Built in: show or hide them on Combos.")
                .font(.callout).foregroundStyle(.secondary)
            // Per gesture, in the same order as on Combos.
            ForEach(MoveRow.allCases) { row in
                ComboCard(title: row.title, detail: nil, moves: MoveCatalog.moves(for: row), onExport: nil, onDelete: nil)
            }
        }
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
                        + (source == .imported ? (combo.createdWith.map { " · made with TrackpadTool \($0)" } ?? "") : ""),
                      moves: combo.moves,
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
        let count = state.selection.filter { store.comboRowIsOn($0) }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                TextField("Name, like My work setup", text: $state.name)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: state.name) { _ in state.error = nil }
                Text("\(count) \(count == 1 ? "row" : "rows") selected")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize()
                Button("Save combo") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
            Text(state.error ?? " ")
                .font(.caption).foregroundStyle(.red)
                .padding(.top, 4)
                .padding(.bottom, 4)
            ForEach(MoveRow.allCases) { row in
                Divider()
                CreateRow(row: row)
            }
        }
    }

    private func save() {
        let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = MoveRow.allCases.filter { state.selection.contains($0) && store.comboRowIsOn($0) }
        guard !name.isEmpty else { state.error = "Enter a name first."; return }
        guard !rows.isEmpty else { state.error = "Select at least one row."; return }
        guard let combo = store.saveCombo(named: name, rows: rows) else {
            state.error = "These rows have nothing to save."
            return
        }
        state.name = ""
        state.selection = []
        state.error = nil
        state.message = "Saved “\(combo.name)”: its tiles are on the Combos page."
        state.tab = .mine
    }
}

/// One row: its gesture picture and your setup as a tile to select.
private struct CreateRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = ComboCreatorState.shared
    let row: MoveRow

    var body: some View {
        let on = store.comboRowIsOn(row)
        let selected = on && state.selection.contains(row)
        let current = store.currentMove(row)
        VStack(alignment: .leading, spacing: 8) {
            Text(row.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Color.primary : Color.secondary)
            HStack(alignment: .center, spacing: 16) {
                GestureArt(row: row, muted: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(width: 92, height: 66)
                    .opacity(on ? 1 : 0.4)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.07)))
                Button {
                    guard on else { return }
                    if selected { state.selection.remove(row) } else { state.selection.insert(row) }
                    state.error = nil
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(on ? "Your setup" : "Off").font(.system(size: 13, weight: .semibold))
                            if on, let m = current {
                                Text("· \(m.name)").font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 20)
                        }
                        ForEach(on ? store.setupLines(row) : ["macOS as usual"], id: \.self) { line in
                            Text(line).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(10)
                    .frame(width: 210, alignment: .leading)
                    .frame(minHeight: 66)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: selected ? 2 : 1))
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: selected ? "checkmark.square.fill" : "square")
                                .font(.system(size: 16))
                                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                .padding(8)
                        }
                    }
                    .opacity(on ? 1 : 0.45)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(on ? "Select to save this row in the combo" : "Switch this row on on the Combos page to save it")
                .accessibilityValue(selected ? "Selected" : "Not selected")
                Spacer()
            }
        }
        .padding(.vertical, 12)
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
                    ManagedTile(move: move)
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

    var body: some View {
        let hidden = store.isHidden(move.id)
        let explaining = state.explained == move.id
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
                if !explaining { state.explained = move.id }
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
                set: { open in if !open && state.explained == move.id { state.explained = nil } }
            ), arrowEdge: .bottom) {
                MoveExplanation(row: move.row, move: move)
                    .environmentObject(store)
            }
        }
        .help(move.summary)
    }
}
