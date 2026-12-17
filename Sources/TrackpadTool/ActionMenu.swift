import AppKit
import SwiftUI

/// The action picker for one gesture: macOS default and Do nothing on top,
/// then one submenu per module, so the list stays short. Outside Advanced
/// mode, rarely used actions are left out.
struct ActionMenu: View {
    @EnvironmentObject var store: SettingsStore
    /// nil for keyboard shortcuts (every action fits).
    let gesture: Gesture?
    /// The chosen action; nil when the gesture follows another setup.
    let current: ActionKind?
    /// Shown as the first item when the gesture can follow another setup
    /// ("Same as all apps (…)"); nil hides it.
    var inheritTitle: String?
    /// Actions not offered here (e.g. for keyboard shortcuts).
    var exclude: Set<ActionKind> = []
    /// Called with the new action, or nil for "same as …".
    let onSelect: (ActionKind?) -> Void

    var body: some View {
        // A native pull-down that fills its menu only when you open it: a
        // SwiftUI Menu builds every item up front, and a page with 30
        // gestures meant thousands of menu items before it could show.
        LazyPullDown(title: label) { buildMenu() }
            .fixedSize()
    }

    private func buildMenu() -> [MenuEntry] {
        var out: [MenuEntry] = []
        if let title = inheritTitle {
            out.append(.item(title, checked: current == nil) { onSelect(nil) })
            out.append(.separator)
        }
        for group in groups {
            let items: [MenuEntry] = group.actions.map { k in
                .item(k.title, checked: k == current) { onSelect(k) }
            }
            if group.category == nil {
                out += items
                out.append(.separator)
            } else {
                out.append(.submenu(submenuTitle(group), items))
            }
        }
        return out
    }

    private var groups: [SettingsStore.OptionGroup] {
        store.optionGroups(current: current, gesture: gesture).compactMap { g in
            let actions = g.actions.filter { !exclude.contains($0) || $0 == current }
            return actions.isEmpty ? nil : SettingsStore.OptionGroup(category: g.category, actions: actions)
        }
    }

    private var label: String {
        guard let k = current else { return inheritTitle ?? "macOS default" }
        return k.title
    }

    /// A submenu that holds the chosen action gets a dot, so you can tell
    /// where it is without opening every submenu.
    private func submenuTitle(_ group: SettingsStore.OptionGroup) -> String {
        if let c = current, group.actions.contains(c) { return "\(group.title)  •" }
        return group.title
    }
}

/// One line of a LazyPullDown's menu.
enum MenuEntry {
    case item(String, checked: Bool, () -> Void)
    case separator
    case submenu(String, [MenuEntry])
}

/// A native pull-down button whose menu is built when it opens (its
/// delegate's menuNeedsUpdate), not when the page draws.
struct LazyPullDown: NSViewRepresentable {
    let title: String
    let build: () -> [MenuEntry]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.bezelStyle = .flexiblePush
        button.menu?.delegate = context.coordinator
        button.menu?.autoenablesItems = false
        button.setContentHuggingPriority(.required, for: .horizontal)
        update(button, context: context)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        update(button, context: context)
    }

    private func update(_ button: NSPopUpButton, context: Context) {
        context.coordinator.build = build
        // On glass with white content (dark scheme), a dark button.
        button.appearance = context.environment.colorScheme == .dark ? NSAppearance(named: .darkAqua) : nil
        button.controlSize = context.environment.controlSize == .small ? .small
            : context.environment.controlSize == .mini ? .mini : .regular
        button.font = .systemFont(ofSize: NSFont.systemFontSize(for: button.controlSize))
        // A pull-down shows its first item as the title.
        guard let menu = button.menu else { return }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: "")) }
        if menu.items[0].title != title {
            menu.items[0].title = title
            button.invalidateIntrinsicContentSize()
        }
        button.setAccessibilityLabel(title)
    }

    final class Coordinator: NSObject, NSMenuDelegate {
        var build: () -> [MenuEntry] = { [] }
        private var actions: [() -> Void] = []

        func menuNeedsUpdate(_ menu: NSMenu) {
            // Keep the title item, refill the rest.
            while menu.items.count > 1 { menu.removeItem(at: 1) }
            actions.removeAll()
            add(build(), to: menu)
        }

        private func add(_ entries: [MenuEntry], to menu: NSMenu) {
            for entry in entries {
                switch entry {
                case .separator:
                    // No separator first or twice in a row.
                    if let last = menu.items.last, !last.isSeparatorItem, menu.items.count > 1 {
                        menu.addItem(.separator())
                    }
                case .item(let title, let checked, let action):
                    let item = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
                    item.target = self
                    item.tag = actions.count
                    item.state = checked ? .on : .off
                    actions.append(action)
                    menu.addItem(item)
                case .submenu(let title, let entries):
                    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    let sub = NSMenu(title: title)
                    sub.autoenablesItems = false
                    add(entries, to: sub)
                    item.submenu = sub
                    menu.addItem(item)
                }
            }
            if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        }

        @objc private func run(_ item: NSMenuItem) {
            guard actions.indices.contains(item.tag) else { return }
            let action = actions[item.tag]
            // After the menu has closed, like a SwiftUI menu.
            DispatchQueue.main.async { action() }
        }
    }
}
