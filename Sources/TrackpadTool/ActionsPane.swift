import AppKit
import SwiftUI

// MARK: - Where actions are used

/// One place an action is set: a gesture (in the normal setup or an app)
/// or a keyboard shortcut.
struct ActionUse: Identifiable {
    let id: String
    let text: String
    let symbol: String
    /// nil for a keyboard shortcut.
    let gesture: Gesture?
    /// nil = normal setup, or an app's bundle identifier.
    let app: String?
}

extension SettingsStore {
    /// Every place an action is set, in a fixed order.
    /// How often each action is used, counted in one pass (the Actions
    /// page needs every count on every redraw).
    func useCounts() -> [ActionKind: Int] {
        var counts: [ActionKind: Int] = [:]
        let perApp = isOn(.perAppGestures)
        for g in Gesture.allCases where isAvailable(g) {
            if let k = settings.bindings[g.key]?.kind { counts[k, default: 0] += 1 }
            if perApp {
                for p in settings.apps.values { if let k = p.bindings[g.key]?.kind { counts[k, default: 0] += 1 } }
            }
        }
        for k in settings.keyShortcuts where k.shortcut != nil { counts[k.action.kind, default: 0] += 1 }
        return counts
    }

    func uses(of kind: ActionKind) -> [ActionUse] {
        var out: [ActionUse] = []
        for g in Gesture.allCases where isAvailable(g) && settings.bindings[g.key]?.kind == kind {
            out.append(ActionUse(id: "n-\(g.key)", text: g.fullTitle, symbol: g.symbol, gesture: g, app: nil))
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
    /// back to following the normal setup.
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
    @Published var selected: ActionKind = .minimizeWindow
    /// The gesture picker under "Add gesture" is open.
    @Published var picking = false
}

private struct CategoryEntry: Identifiable {
    let category: ActionCategory
    let actions: [ActionKind]
    var id: String { category.rawValue }
}

/// Every action as a picture: click one to see it large, the gestures that
/// run it, and to put it on another gesture.
struct ActionsPane: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject var nav: NavigationModel
    @ObservedObject private var page = ActionsPageState.shared

    var body: some View {
        let counts = store.useCounts()
        let sections = self.sections(counts)
        let selected = sections.contains { $0.actions.contains(page.selected) }
            ? page.selected : (sections.first?.actions.first ?? .minimizeWindow)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                PaneHeader(title: "Actions", subtitle: "Click an action to see what it does and which gestures run it.")
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Label(section.category.title, systemImage: section.category.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 130), spacing: 10)],
                                          alignment: .leading, spacing: 10) {
                                    ForEach(section.actions) { kind in
                                        ActionCard(kind: kind, selected: kind == selected,
                                                   uses: counts[kind, default: 0]) {
                                            page.selected = kind
                                            page.picking = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
                }
            }
            Divider()
            ScrollView {
                ActionDetail(kind: selected, nav: nav)
                    .padding(18)
            }
            .frame(width: 320)
        }
    }

    private func sections(_ counts: [ActionKind: Int]) -> [CategoryEntry] {
        ActionCategory.allCases.compactMap { category in
            let actions = category.actions.filter { kind in
                if counts[kind, default: 0] > 0 { return true }
                return store.settings.advancedMode || !kind.isAdvanced
            }
            return actions.isEmpty ? nil : CategoryEntry(category: category, actions: actions)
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

/// A picture with the action's name; a blue count shows how many gestures run it.
private struct ActionCard: View {
    let kind: ActionKind
    let selected: Bool
    let uses: Int
    let onTap: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            ActionArt(kind: kind)
                .frame(height: 58)
            Text(kind.title.replacingOccurrences(of: "…", with: ""))
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10)
            .fill(selected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
        .overlay(alignment: .topTrailing) {
            if uses > 0 {
                Text("\(uses)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.accentColor))
                    .padding(5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: onTap)
        .help(ActionsPane.describe(kind))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(.isButton)
    }
}

/// The chosen action: its picture, what it does, the gestures that run it
/// (as pictures) and a picker to add one.
private struct ActionDetail: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var page = ActionsPageState.shared
    let kind: ActionKind
    @ObservedObject var nav: NavigationModel

    var body: some View {
        let uses = store.uses(of: kind)
        let choices = pickerGroups
        VStack(alignment: .leading, spacing: 12) {
            ActionArt(kind: kind)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            Text(kind.title.replacingOccurrences(of: "…", with: ""))
                .font(.system(size: 17, weight: .semibold))
            Text(ActionsPane.describe(kind))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if kind.hasOptions {
                ActionOptions(kind: kind)
            }
            Divider()
            Text("Gestures").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            if uses.isEmpty {
                Text("No gesture runs this yet.").font(.callout).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(uses) { use in
                        UseCell(use: use) { store.removeUse(use) }
                    }
                }
            }
            Button {
                page.picking.toggle()
            } label: {
                Label(page.picking ? "Done" : "Add gesture", systemImage: page.picking ? "checkmark" : "plus")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            if page.picking {
                if choices.isEmpty {
                    Text("No gesture in use fits this action.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(choices) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.group.title).font(.caption).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], alignment: .leading, spacing: 8) {
                            ForEach(entry.gestures) { g in
                                Button {
                                    attach(g)
                                } label: {
                                    GestureCell(gesture: g, note: nowDoing(g))
                                }
                                .buttonStyle(.plain)
                                .help(nowDoing(g).map { "Now: \($0)" } ?? "Not used yet")
                            }
                        }
                    }
                }
            }
        }
    }

    /// Gestures (shown on the Gestures page) that can run this action and
    /// don't already.
    private var pickerGroups: [PickerGroup] {
        GestureGroup.allCases.compactMap { group in
            guard store.showsGroup(group) else { return nil }
            let list = group.gestures.filter { kind.fits($0) && store.globalConfig(for: $0).kind != kind }
            return list.isEmpty ? nil : PickerGroup(group: group, gestures: list)
        }
    }

    /// What a gesture does now, or nil when it's still macOS's.
    private func nowDoing(_ g: Gesture) -> String? {
        let k = store.globalConfig(for: g).kind
        return k == .macDefault ? nil : k.title.replacingOccurrences(of: "…", with: "")
    }

    private func attach(_ g: Gesture) {
        if let current = nowDoing(g) {
            let alert = NSAlert()
            alert.messageText = "\(g.fullTitle) now does “\(current)”."
            alert.informativeText = "Replace it with “\(kind.title.replacingOccurrences(of: "…", with: ""))”?"
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        store.update(g, app: nil) { $0 = ActionConfig(kind: kind) }
        Log.breadcrumb("Actions page: \(kind.title) → \(g.fullTitle)")
        page.picking = false
        if kind.needsSetup {
            // A shortcut to record or an app to choose: finish on the Gestures page.
            nav.app = nil
            nav.pane = .gestures
        }
    }
}

private struct PickerGroup: Identifiable {
    let group: GestureGroup
    let gestures: [Gesture]
    var id: String { group.rawValue }
}

/// A gesture that runs the action: its picture, its name, and × to take it off.
private struct UseCell: View {
    let use: ActionUse
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 3) {
            Group {
                if let g = use.gesture {
                    GestureArt(g)
                } else {
                    Image(systemName: "command")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 46)
            Text(use.text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(alignment: .topTrailing) {
            if use.gesture != nil {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(use.app == nil ? "Set this gesture back to macOS default" : "Let this gesture follow your normal setup again")
                .accessibilityLabel("Remove \(use.text)")
                .padding(2)
            }
        }
    }
}

/// A gesture to pick: its picture and name, plus what it does now.
private struct GestureCell: View {
    let gesture: Gesture
    let note: String?

    var body: some View {
        VStack(spacing: 3) {
            GestureArt(gesture)
                .frame(height: 46)
            Text(gesture.title)
                .font(.system(size: 10))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let n = note {
                Text(n)
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
        .contentShape(Rectangle())
    }
}
