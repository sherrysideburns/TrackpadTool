import AppKit
import SwiftUI

/// The dropdown under the menu bar icon: your combo (or, in Advanced mode,
/// every gesture with its action), changeable right there.
struct MenuBarPanel: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var status: StatusWatcher
    @ObservedObject private var ui = PanelState.shared
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !status.accessibilityTrusted {
                HStack(spacing: 8) {
                    Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(.orange)
                    Text("Needs Accessibility permission").font(.system(size: 12))
                    Spacer()
                    Button("Open Settings…") { AX.requestTrust(); ConflictChecker.openAccessibilitySettings() }
                        .controlSize(.small)
                        .help("Opens Privacy & Security › Accessibility in System Settings")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
                Divider()
            }
            if let message = TrackpadWatch.message(status.trackpad) {
                // No trackpad, or this macOS can't read one: nothing to press.
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(message.title).font(.system(size: 12))
                        Text(message.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .accessibilityElement(children: .combine)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
                Divider()
            }
            if Log.previousSessionEndedUnexpectedly && !ui.crashNoticeDismissed {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Stopped unexpectedly last time").font(.system(size: 12))
                    Spacer()
                    Button("Report…") { (NSApp.delegate as? AppDelegate)?.showReport() }
                        .controlSize(.small)
                    Button {
                        ui.crashNoticeDismissed = true
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Dismiss")
                    .accessibilityLabel("Dismiss")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
                Divider()
            }
            if store.settings.advancedMode {
                // Advanced: every gesture with its own action, as before.
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let note = note {
                            Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        if visibleGroups.isEmpty {
                            Text("No gestures set up yet. Show all gestures to pick one.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 12)
                        }
                        ForEach(visibleGroups) { entry in
                            section(entry.group, entry.gestures)
                        }
                        Button(ui.showAll ? "Show only gestures in use" : "Show all gestures (\(hiddenCount) more)") {
                            ui.showAll.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .opacity(hiddenCount == 0 && !ui.showAll ? 0 : 1)
                    }
                    .padding(14)
                }
                .frame(height: listHeight)
                .opacity(store.settings.enabled ? 1 : 0.45)
            } else {
                comboList
                    .opacity(store.settings.enabled ? 1 : 0.45)
            }
            Divider()
            HStack {
                Button {
                    openSettings()
                } label: {
                    Label("Settings…", systemImage: "gearshape")
                }
                Spacer()
                if store.settings.showCalibrateInMenu && store.isOn(.forcePress) && store.showsGroup(.forcePress) {
                    Button {
                        (NSApp.delegate as? AppDelegate)?.showCalibration()
                    } label: {
                        Label("Calibrate…", systemImage: "hand.point.up.braille")
                    }
                    .help("Match your force press to your Mac’s force click")
                    Spacer()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 370)
    }

    /// Without Advanced mode: the combo, one row per kind of gesture.
    private var comboList: some View {
        let groups = store.comboGroups
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your combo").font(.system(size: 12, weight: .semibold))
                Spacer()
                Menu("Load a combo") {
                    ForEach(groups) { group in
                        Section(group.title) {
                            ForEach(group.combos) { combo in
                                Button(combo.name) {
                                    guard store.confirmLoad(combo) else { return }
                                    store.applyCombo(combo)
                                    GlassHUD.shared.show(symbol: "square.grid.3x2", text: "Combo “\(combo.name)” loaded")
                                }
                            }
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .controlSize(.small)
            }
            ForEach(MoveRow.main) { row in
                MenuComboRow(row: row)
            }
        }
        .padding(14)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("TrackpadTool").font(.system(size: 13, weight: .semibold))
                Text(store.settings.enabled ? "Gestures on · version \(AppInfo.version)" : "Paused · version \(AppInfo.version)")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: $store.settings.enabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// The dropdown always shows the setup for all apps.
    private let scope: String? = nil

    private var note: String? {
        if store.isOn(.perAppGestures) && !store.settings.apps.isEmpty && store.settings.advancedMode {
            return "Your setup for all apps. Per-app changes are in Settings."
        }
        return nil
    }

    /// A gesture is "in use" in this view when it does something here.
    private func inUse(_ g: Gesture) -> Bool {
        store.globalConfig(for: g).kind != .macDefault
    }

    private var visibleGroups: [GroupEntry] {
        GestureGroup.allCases.compactMap { group in
            guard store.showsGroup(group) else { return nil }
            let list = ui.showAll ? group.gestures : group.gestures.filter(inUse)
            return list.isEmpty ? nil : GroupEntry(group: group, gestures: list)
        }
    }

    private var hiddenCount: Int {
        GestureGroup.allCases.filter { store.showsGroup($0) }
            .flatMap(\.gestures).filter { !inUse($0) }.count
    }

    /// Grows with the list, up to a scrolling maximum.
    private var listHeight: CGFloat {
        let groups = visibleGroups
        let rows = groups.reduce(0) { $0 + $1.gestures.count }
        let estimate = CGFloat(groups.count) * 34 + CGFloat(rows) * 31 + (note == nil ? 0 : 30) + 70
        return min(max(estimate, 140), 460)
    }

    private func section(_ group: GestureGroup, _ gestures: [Gesture]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(group.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                // By gesture, not position: the list changes with "Show all".
                ForEach(gestures) { gesture in
                    if gesture != gestures.first { Divider().padding(.leading, 34) }
                    MenuGestureRow(gesture: gesture, scope: scope, openSettings: openSettings)
                }
            }
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
    }
}

private struct GroupEntry: Identifiable {
    let group: GestureGroup
    let gestures: [Gesture]
    var id: String { group.rawValue }
}

/// What the dropdown shows; kept while it closes and opens again.
final class PanelState: ObservableObject {
    static let shared = PanelState()
    @Published var showAll = false
    @Published var crashNoticeDismissed = false
}

struct MenuGestureRow: View {
    @EnvironmentObject var store: SettingsStore
    let gesture: Gesture
    /// nil = normal setup (the dropdown shows no app setups).
    let scope: String?
    let openSettings: () -> Void

    var body: some View {
        let stored = store.storedConfig(for: gesture, app: scope)
        let config = stored ?? store.globalConfig(for: gesture)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: gesture.symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(config.kind == .macDefault ? Color.secondary : Color.accentColor)
                    .frame(width: 18)
                Text(gesture.title).font(.system(size: 12.5))
                Spacer(minLength: 6)
                ActionMenu(gesture: gesture,
                           current: scope != nil && stored == nil ? nil : config.kind,
                           inheritTitle: scope == nil ? nil : "Same as normal",
                           onSelect: select)
                    .controlSize(.small)
            }
            if needsSetup(config) {
                Button("Finish setting this up in Settings") {
                    NavigationModel.shared.pane = .combos
                    openSettings()
                }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .padding(.leading, 26)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }

    private func select(_ kind: ActionKind?) {
        if let kind = kind {
            store.update(gesture, app: scope) { $0.kind = kind }
        } else if let scope = scope {
            store.clearOverride(gesture, app: scope)
        }
    }

    private func needsSetup(_ c: ActionConfig) -> Bool {
        (c.kind == .keyboardShortcut && c.shortcut == nil) || (c.kind == .openApp && c.appPath == nil && c.appID == nil)
    }
}

/// A combo row in the dropdown: its switch, its name and the chosen tile.
private struct MenuComboRow: View {
    @EnvironmentObject var store: SettingsStore
    let row: MoveRow

    var body: some View {
        let on = store.comboRowIsOn(row)
        let current = store.currentMove(row)
        let chosen = on ? current : store.rememberedMove(row)
        // Built before the menu, not inside it.
        let moves = store.visibleTiles(for: row, keeping: chosen?.id)
        let label = on ? (current?.name ?? "Custom") : "Off"
        HStack(spacing: 10) {
            Toggle(row.title, isOn: Binding(
                get: { on },
                set: { store.setComboRow(row, on: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            Image(systemName: row.symbol)
                .frame(width: 18)
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
            Text(row.title)
                .font(.system(size: 12))
                .foregroundStyle(on ? Color.primary : Color.secondary)
            Spacer()
            Menu {
                ForEach(moves) { move in
                    Button((move.id == chosen?.id ? "✓ " : "") + move.name) { store.applyMove(move) }
                }
            } label: {
                Text(label).font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .controlSize(.small)
        }
    }
}
