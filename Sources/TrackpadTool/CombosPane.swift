import AppKit
import SwiftUI

/// Which row's explanation is open; kept while you switch pages.
final class CombosPageState: ObservableObject {
    static let shared = CombosPageState()
    @Published var explained: MoveRow?
}

/// The main page: one row per kind of gesture, one tile (move) per row.
struct CombosPane: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var status: StatusWatcher
    @ObservedObject var nav: NavigationModel
    @ObservedObject private var page = CombosPageState.shared
    @StateObject private var conflicts = ConflictChecker()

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
                        Menu("Load a ready combo") {
                            ForEach(MoveCatalog.combos) { combo in
                                Button(combo.name) { load(combo) }
                            }
                        }
                        .fixedSize()
                    }
                    VStack(spacing: 0) {
                        ForEach(MoveRow.allCases) { row in
                            ComboRowView(row: row)
                            if row != MoveRow.allCases.last { Divider() }
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
                    Text("A row that's off leaves those gestures to macOS. Want to set every gesture yourself? Turn on Advanced mode in General.")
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

    var body: some View {
        let on = store.comboRowIsOn(row)
        let current = store.currentMove(row)
        let chosen = on ? current : store.rememberedMove(row)
        let custom = on && current == nil
        let moves = MoveCatalog.moves(for: row)
        HStack(alignment: .center, spacing: 16) {
            Toggle(row.title, isOn: Binding(
                get: { on },
                set: { value in
                    if !value && page.explained == row { page.explained = nil }
                    store.setComboRow(row, on: value)
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .help(on ? "On: TrackpadTool handles these gestures" : "Off: macOS as usual")
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(row.title).font(.system(size: 13, weight: .semibold))
                    if !on {
                        Text("Off: macOS as usual").font(.caption).foregroundStyle(.secondary)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(moves) { move in
                            tile(move: move, selected: chosen?.id == move.id, on: on)
                        }
                        if custom {
                            tile(move: nil, selected: true, on: on)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .opacity(on ? 1 : 0.45)
                if let note = store.overrideNote(row) {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                if on, let m = current, store.ignoredActions(m) {
                    Label("Some of these actions are switched off in Modules (Advanced).", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 12)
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
private struct MoveExplanation: View {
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
            TrackpadPicture(kind: row.kind)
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
            Text("Try it now on your trackpad.")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(width: 300)
    }

    private func actionTitle(_ g: Gesture) -> String {
        if let m = move {
            let kind = m.action(for: g)
            return kind == .macDefault ? "What macOS does" : kind.title.replacingOccurrences(of: "…", with: "")
        }
        let config = store.settings.bindings[g.key] ?? .macDefault
        switch config.kind {
        case .macDefault: return "What macOS does"
        case .keyboardShortcut: return config.shortcut.map { "Shortcut \($0.display)" } ?? "Keyboard shortcut"
        case .openApp: return "Open " + (config.resolvedAppURL?.deletingPathExtension().lastPathComponent ?? "an app")
        default: return config.kind.title.replacingOccurrences(of: "…", with: "")
        }
    }
}

/// A trackpad drawn with arrows (swipes), a ring (a click) or its corners.
private struct TrackpadPicture: View {
    let kind: MoveRow.Kind

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.secondary.opacity(0.5), lineWidth: 1.5)
            switch kind {
            case .swipe:
                fingers
                arrow("arrow.up").offset(y: -36)
                arrow("arrow.down").offset(y: 38)
                arrow("arrow.left").offset(x: -62)
                arrow("arrow.right").offset(x: 62)
            case .click:
                fingers
                Circle()
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    .frame(width: 58, height: 58)
            case .corner:
                VStack {
                    HStack { corner; Spacer(); corner }
                    Spacer()
                    HStack { corner; Spacer(); corner }
                }
                .padding(8)
            }
        }
        .frame(width: 190, height: 120)
    }

    private var fingers: some View {
        HStack(alignment: .top, spacing: 6) {
            dot.offset(y: 4)
            dot
            dot.offset(y: 4)
        }
    }

    private var dot: some View {
        Circle().fill(Color.accentColor.opacity(0.55)).frame(width: 11, height: 11)
    }

    private var corner: some View {
        RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.3)).frame(width: 38, height: 26)
    }

    private func arrow(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accentColor)
    }
}
