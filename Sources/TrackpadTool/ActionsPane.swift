import AppKit
import SwiftUI

// MARK: - Where actions are used

/// One place an action is set: a gesture (in the normal setup, the Stage
/// Manager setup or an app) or a keyboard shortcut.
struct ActionUse: Identifiable {
    let id: String
    let text: String
    let symbol: String
    /// nil for a keyboard shortcut.
    let gesture: Gesture?
    /// nil = normal setup, Settings.stageScope, or an app's bundle identifier.
    let app: String?
}

extension SettingsStore {
    /// Every place an action is set, in a fixed order.
    func uses(of kind: ActionKind) -> [ActionUse] {
        var out: [ActionUse] = []
        for g in Gesture.allCases where isAvailable(g) && settings.bindings[g.key]?.kind == kind {
            out.append(ActionUse(id: "n-\(g.key)", text: g.fullTitle, symbol: g.symbol, gesture: g, app: nil))
        }
        if stageSetEnabled {
            for g in Gesture.allCases where isAvailable(g) && settings.stageBindings[g.key]?.kind == kind {
                out.append(ActionUse(id: "s-\(g.key)", text: "\(g.fullTitle), with Stage Manager on",
                                     symbol: g.symbol, gesture: g, app: Settings.stageScope))
            }
        }
        if isOn(.perAppGestures) {
            for entry in sortedApps {
                for g in Gesture.allCases where isAvailable(g) && entry.profile.bindings[g.key]?.kind == kind {
                    out.append(ActionUse(id: "a-\(entry.id)-\(g.key)", text: "\(g.fullTitle), in \(entry.profile.name)",
                                         symbol: g.symbol, gesture: g, app: entry.id))
                }
            }
        }
        for k in settings.keyShortcuts where k.action.kind == kind {
            if let s = k.shortcut {
                out.append(ActionUse(id: "k-\(k.id.uuidString)", text: "Keyboard shortcut \(s.display)",
                                     symbol: "command", gesture: nil, app: nil))
            }
        }
        return out
    }

    /// Takes an action off a gesture: back to macOS default, or for an app
    /// or the Stage Manager setup, back to following the normal setup.
    func removeUse(_ use: ActionUse) {
        guard let g = use.gesture else { return }
        if let app = use.app {
            clearOverride(g, app: app)
        } else {
            update(g, app: nil) { $0 = .macDefault }
        }
    }
}

// MARK: - Options per action

extension ActionKind {
    /// Has settings of its own (shown by ActionOptions).
    var hasOptions: Bool { self == .minimizeWindow || self == .volumeSlider }
}

/// Settings that belong to one action, shown under it on the Actions page
/// and under every gesture that runs it.
struct ActionOptions: View {
    @EnvironmentObject var store: SettingsStore
    let kind: ActionKind

    var body: some View {
        switch kind {
        case .minimizeWindow:
            Toggle(isOn: $store.settings.minimizeUnderPointer) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Minimize the window under the pointer")
                    Text("Instead of the front window. Over the desktop, the Dock or the menu bar, the front window goes.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
        case .volumeSlider:
            HStack {
                Text("Slider speed").foregroundStyle(.secondary)
                Spacer()
                Picker("Slider speed", selection: $store.settings.sliderSpeed) {
                    ForEach(SliderSpeed.allCases) { speed in
                        Text(speed.title).tag(speed)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        default:
            EmptyView()
        }
    }
}

// MARK: - The Actions page

/// What the Actions page shows; kept while you switch pages.
final class ActionsPageState: ObservableObject {
    static let shared = ActionsPageState()
    @Published var onlyUsed = false
    /// Where "Attach" puts an action: "" = normal (all apps),
    /// Settings.stageScope, or an app's bundle identifier.
    @Published var scope = ""
}

private struct ActionEntry: Identifiable {
    let kind: ActionKind
    let uses: [ActionUse]
    var id: String { kind.rawValue }
}

private struct CategoryEntry: Identifiable {
    let category: ActionCategory
    let rows: [ActionEntry]
    var id: String { category.rawValue }
}

private struct ScopeEntry: Identifiable {
    let id: String
    let title: String
}

struct ActionsPane: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var nav: NavigationModel
    @ObservedObject private var page = ActionsPageState.shared

    var body: some View {
        let sections = self.sections
        let scopes = self.scopes
        VStack(spacing: 0) {
            PaneHeader(title: "Actions",
                       subtitle: "Every action, what it does and where you use it. Attach one to a gesture right here.")
            Form {
                Section {
                    Toggle("Only show actions in use", isOn: $page.onlyUsed)
                    if scopes.count > 1 {
                        Picker("Attach for", selection: $page.scope) {
                            ForEach(scopes) { s in
                                Text(s.title).tag(s.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                if sections.isEmpty {
                    Section {
                        Text("No actions in use yet. Turn off “Only show actions in use” to see them all.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(sections) { section in
                    Section {
                        ForEach(section.rows) { row in
                            ActionRow(entry: row, scope: currentScope, onAttach: attach)
                        }
                    } header: {
                        Label(section.category.title, systemImage: section.category.symbol)
                    }
                }
                Section {
                    Text(store.settings.advancedMode
                         ? "Actions of switched-off modules aren't listed: turn them on in Modules."
                         : "Actions of switched-off modules aren't listed, and Advanced mode (General) shows more.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }

    /// The setup "Attach" changes; one that no longer exists falls back to normal.
    private var currentScope: String? {
        let s = page.scope
        if s.isEmpty { return nil }
        if s == Settings.stageScope { return store.stageSetEnabled ? s : nil }
        guard store.settings.advancedMode, store.isOn(.perAppGestures), store.settings.apps[s] != nil else { return nil }
        return s
    }

    private var scopes: [ScopeEntry] {
        let perApp = store.settings.advancedMode && store.isOn(.perAppGestures)
        var list = [ScopeEntry(id: "", title: perApp ? "All apps" : "Normal")]
        if store.stageSetEnabled { list.append(ScopeEntry(id: Settings.stageScope, title: "While Stage Manager is on")) }
        if perApp {
            for entry in store.sortedApps { list.append(ScopeEntry(id: entry.id, title: entry.profile.name)) }
        }
        return list
    }

    private var sections: [CategoryEntry] {
        ActionCategory.allCases.compactMap { category in
            let rows = category.actions.compactMap { kind -> ActionEntry? in
                let uses = store.uses(of: kind)
                let offered: Bool = {
                    if let m = kind.module, !store.isOn(m) { return false }
                    return store.settings.advancedMode || !kind.isAdvanced
                }()
                guard offered || !uses.isEmpty else { return nil }
                if page.onlyUsed && uses.isEmpty { return nil }
                return ActionEntry(kind: kind, uses: uses)
            }
            return rows.isEmpty ? nil : CategoryEntry(category: category, rows: rows)
        }
    }

    private func attach(_ kind: ActionKind, _ gesture: Gesture) {
        let scope = currentScope
        store.update(gesture, app: scope) { $0 = ActionConfig(kind: kind) }
        Log.breadcrumb("Actions page: \(kind.title) → \(gesture.fullTitle)")
        if kind.needsSetup {
            // A shortcut to record or an app to choose: finish on the Gestures page.
            nav.app = scope
            nav.pane = .gestures
        } else {
            GlassHUD.shared.show(symbol: "checkmark.circle", text: "\(gesture.title): \(kind.title)")
        }
    }

    /// What an action does, without a gesture in mind.
    static func describe(_ kind: ActionKind) -> String {
        switch kind {
        case .keyboardShortcut: return "Presses a keyboard shortcut you record, as if you typed it."
        case .openApp: return "Opens an app you choose, or brings it to the front if it's already open."
        case .middleClick: return ActionConfig(kind: kind).explanation(for: .threeClick)
        default: return ActionConfig(kind: kind).explanation(for: .threeSwipeUp)
        }
    }
}

private struct AttachItem: Identifiable {
    let gesture: Gesture
    let label: String
    var id: String { gesture.rawValue }
}

private struct AttachGroup: Identifiable {
    let group: GestureGroup
    let items: [AttachItem]
    var id: String { group.rawValue }
}

private struct ActionRow: View {
    @EnvironmentObject var store: SettingsStore
    let entry: ActionEntry
    let scope: String?
    let onAttach: (ActionKind, Gesture) -> Void

    var body: some View {
        // Worked out before the menu, not inside it.
        let groups = attachGroups
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.kind.title.replacingOccurrences(of: "…", with: ""))
                    Text(ActionsPane.describe(entry.kind))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Menu("Attach") {
                    ForEach(groups) { g in
                        Menu(g.group.title) {
                            ForEach(g.items) { item in
                                Button(item.label) { onAttach(entry.kind, item.gesture) }
                            }
                        }
                    }
                }
                .disabled(groups.isEmpty)
                .help(groups.isEmpty ? "No gesture in use fits this action" : "Put this action on a gesture")
                .fixedSize()
            }
            ForEach(entry.uses) { use in
                HStack(spacing: 8) {
                    Image(systemName: use.symbol)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                    Text(use.text).font(.callout)
                    Spacer()
                    if use.gesture != nil {
                        Button {
                            store.removeUse(use)
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(use.app == nil ? "Set this gesture back to macOS default" : "Let this gesture follow your normal setup again")
                    }
                }
                .padding(.leading, 4)
            }
            if entry.kind.hasOptions {
                ActionOptions(kind: entry.kind)
                    .padding(.leading, 4)
            }
        }
        .padding(.vertical, 2)
    }

    /// Gestures on the Gestures page that can run this action, with what
    /// they do now.
    private var attachGroups: [AttachGroup] {
        GestureGroup.allCases.compactMap { group in
            guard store.showsGroup(group) else { return nil }
            let items = group.gestures.filter { entry.kind.fits($0) }.map { g -> AttachItem in
                let stored = store.storedConfig(for: g, app: scope)
                let now = (stored ?? store.globalConfig(for: g)).kind
                if now == entry.kind { return AttachItem(gesture: g, label: "\(g.title) ✓") }
                if now == .macDefault { return AttachItem(gesture: g, label: g.title) }
                return AttachItem(gesture: g, label: "\(g.title) (now \(now.title.replacingOccurrences(of: "…", with: "")))")
            }
            return items.isEmpty ? nil : AttachGroup(group: group, items: items)
        }
    }
}
