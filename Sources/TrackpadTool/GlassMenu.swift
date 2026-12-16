import AppKit
import SwiftUI

// MARK: - Glass menu (macOS 26 and later, Advanced mode off)
//
// The menu bar dropdown as loose glass tiles floating over the desktop,
// like Control Center: a tile per combo row with its on/off circle, the
// combo, and round buttons. Clicking a row tile grows it into a panel with
// its tiles; picking one melts it back. Older macOS and Advanced mode keep
// the popover (MenuBarPanel).

final class GlassMenuState: ObservableObject {
    static let shared = GlassMenuState()
    /// The glass is on screen (drives the materialize animation).
    @Published var isShown = false
    /// The icons and text on the glass; they arrive just after the glass.
    @Published var contentShown = false
    /// Tiles melt into each other (growing a row) instead of materializing
    /// (opening and closing the menu).
    @Published var morphing = false
    /// The row grown into a panel, or nil for the grid.
    @Published var expanded: MoveRow?
    /// The tile whose ⓘ explanation is open.
    @Published var explained: String?
    /// Advanced mode: one glass panel with every gesture instead of tiles.
    @Published var advanced = false
    /// The row whose button flashes white because it was just switched.
    @Published var flashing: MoveRow?
    /// Rows whose tiles are still a small drop at the button (growing out
    /// or shrinking back in).
    @Published var budding: Set<MoveRow> = []
    /// Rows whose button and tiles are melted together, during the split.
    @Published var melted: Set<MoveRow> = []
    /// The row whose button dips in, just before the drop comes out.
    @Published var pressing: MoveRow?
    /// Rows whose tiles' text is hidden while the glass moves.
    @Published var quiet: Set<MoveRow> = []
}

private final class GlassMenuWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class GlassMenuController {
    static let shared = GlassMenuController()

    /// Room for the grid, the grown row panel and the glass shadow; in
    /// Advanced mode for the list of every gesture.
    static func size(advanced: Bool) -> NSSize {
        advanced ? NSSize(width: 370 + glassMargin * 2, height: 640)
                 : NSSize(width: listWidth + glassMargin * 2, height: 740)
    }

    private var window: GlassMenuWindow?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var closeToken = 0
    private var onClose: (() -> Void)?

    var isShown: Bool { GlassMenuState.shared.isShown }

    func show(below button: NSStatusBarButton, status: StatusWatcher,
              openSettings: @escaping () -> Void, onClose: @escaping () -> Void) {
        guard let anchor = button.window?.frame else { return }
        self.onClose = onClose
        let w = window ?? make(status: status, openSettings: openSettings)
        window = w
        let advanced = SettingsStore.shared.settings.advancedMode
        GlassMenuState.shared.advanced = advanced
        let size = Self.size(advanced: advanced)
        let screen = button.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = anchor.midX - size.width / 2
        x = min(max(x, visible.minX + 4), visible.maxX - size.width - 4)
        // The glass starts 24 pt into the window; keep it just under the menu bar.
        let y = anchor.minY - size.height + 18
        w.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        closeToken += 1
        let state = GlassMenuState.shared
        state.expanded = nil
        state.explained = nil
        state.morphing = false
        state.contentShown = false
        w.makeKeyAndOrderFront(nil)
        // First the glass, out of thin air; then what's on it.
        animate(GlassMotion.appear) { state.isShown = true }
        let token = closeToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self = self, self.closeToken == token else { return }
            self.animate(.easeOut(duration: 0.22)) { state.contentShown = true }
        }
        startWatching()
    }

    func close() {
        guard isShown else { return }
        stopWatching()
        let state = GlassMenuState.shared
        state.explained = nil
        state.morphing = false
        closeToken += 1
        let token = closeToken
        // First what's on the glass, then the glass itself.
        animate(.easeIn(duration: 0.1)) { state.contentShown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self = self, self.closeToken == token else { return }
            self.animate(GlassMotion.close) {
                state.expanded = nil
                state.isShown = false
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, self.closeToken == token else { return }
            self.window?.orderOut(nil)
        }
        onClose?()
        onClose = nil
    }

    private func make(status: StatusWatcher, openSettings: @escaping () -> Void) -> GlassMenuWindow {
        let w = GlassMenuWindow(contentRect: NSRect(origin: .zero, size: Self.size(advanced: false)),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        w.level = .popUpMenu
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false          // the glass draws its own shadow
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        // Like Control Center: dark glass with light text in light and dark
        // mode. Light-mode glass over a white window looks milky white.
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = NSHostingView(rootView:
            GlassMenuView(status: status, openSettings: openSettings)
                .environmentObject(SettingsStore.shared)
                .environment(\.colorScheme, .dark))
        return w
    }

    private func startWatching() {
        stopWatching()
        // A click in another app, or Escape, closes the menu.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.close()
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return event }   // Escape
            let state = GlassMenuState.shared
            if state.expanded != nil {
                state.morphing = true
                state.explained = nil
                self?.animate(GlassMotion.close) { state.expanded = nil }
            } else {
                self?.close()
            }
            return nil
        }) { monitors.append(m) }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.close() })
    }

    private func stopWatching() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }

    func animate(_ animation: Animation, _ change: () -> Void) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : animation, change)
    }
}

// MARK: - The view

private let unit: CGFloat = 64
private let gap: CGFloat = 10
private let wide: CGFloat = unit * 2 + gap          // 138
private let full: CGFloat = unit * 4 + gap * 3      // 286
/// The menu with its rows, like the Combos page.
let listWidth: CGFloat = 420

struct GlassMenuView: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = GlassMenuState.shared
    @ObservedObject var status: StatusWatcher
    let openSettings: () -> Void
    @Namespace private var glass

    var body: some View {
        VStack(spacing: 0) {
            GlassGroup(spacing: gap) {
                if state.isShown {
                    VStack(spacing: gap) {
                        if state.advanced {
                            advancedPanel
                        } else {
                            if !status.accessibilityTrusted { permissionNotice }
                            tilesOrPanel
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(glassMargin)
        .frame(width: GlassMenuController.size(advanced: state.advanced).width,
               height: GlassMenuController.size(advanced: state.advanced).height, alignment: .top)
        // A click on the empty space around the glass closes the menu.
        .background(Color.white.opacity(0.001).onTapGesture { GlassMenuController.shared.close() })
    }

    @ViewBuilder
    private var tilesOrPanel: some View {
        comboRows
    }

    // MARK: Rows, like the Combos page

    /// The top bar, a glass tile per row (title, the gesture picture as its
    /// switch, its tiles to pick right there) and the round buttons.
    private var comboRows: some View {
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                header.frame(maxWidth: .infinity)
                comboBar
            }
            ForEach(MoveRow.allCases) { row in
                GlassComboRow(row: row, contentShown: state.contentShown, glass: glass)
            }
            HStack(spacing: gap) {
                roundButton("Settings", symbol: "gearshape", id: "settings") { openSettings() }
                roundButton("Calibrate force press", symbol: "hand.point.up.braille", id: "calibrate") {
                    GlassMenuController.shared.close()
                    (NSApp.delegate as? AppDelegate)?.showCalibration()
                }
                roundButton("Advanced mode", symbol: "slider.horizontal.3", id: "advanced") {
                    GlassMenuController.shared.close()
                    store.settings.advancedMode = true
                    openSettings()
                }
                roundButton("Quit TrackpadTool", symbol: "power", id: "quit") { NSApp.terminate(nil) }
            }
        }
        .frame(width: listWidth)
    }

    /// The ready combo in use, with back and forward to load another.
    private var comboBar: some View {
        let combos = MoveCatalog.combos
        let index = store.currentComboIndex
        return HStack(spacing: 6) {
            Button { step(-1) } label: {
                Image(systemName: "backward.fill").frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .help("Previous combo")
            .accessibilityLabel("Previous combo")
            VStack(spacing: 1) {
                Text(index.map { combos[$0].name } ?? "Your own")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("Combo").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            Button { step(1) } label: {
                Image(systemName: "forward.fill").frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .help("Next combo")
            .accessibilityLabel("Next combo")
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(width: (listWidth - gap) / 2, height: unit)
        .opacity(state.contentShown ? 1 : 0)
        .menuGlass(in: Capsule())
        .glassEntrance(materialize: true)
        .glassMorph("combo", in: glass)
    }

    @ViewBuilder
    private var oldTilesOrPanel: some View {
        if let row = state.expanded {
            GlassRowPanel(row: row, close: collapse, openSettings: openSettings)
                .glassEntrance(materialize: !state.morphing)
                .glassMorph("row.\(row.rawValue)", in: glass)
        } else {
            grid
        }
    }

    /// Advanced mode: the list of every gesture on one pane of glass.
    private var advancedPanel: some View {
        MenuBarPanel(status: status, openSettings: openSettings)
            .opacity(state.contentShown ? 1 : 0)
            .menuGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .glassEntrance(materialize: true)
            .glassMorph("advanced", in: glass)
    }

    private var grid: some View {
        VStack(spacing: gap) {
            HStack(alignment: .top, spacing: gap) {
                VStack(spacing: gap) {
                    header
                    rowTile(.threeSwipes)
                }
                comboTile
            }
            HStack(spacing: gap) {
                rowTile(.fourSwipes)
                rowTile(.corners)
            }
            HStack(spacing: gap) {
                rowTile(.threeClick)
                rowTile(.fourClick)
            }
            HStack(spacing: gap) {
                roundButton("Settings", symbol: "gearshape", id: "settings") { openSettings() }
                roundButton("Calibrate force press", symbol: "hand.point.up.braille", id: "calibrate") {
                    GlassMenuController.shared.close()
                    (NSApp.delegate as? AppDelegate)?.showCalibration()
                }
                roundButton("Advanced mode", symbol: "slider.horizontal.3", id: "advanced") {
                    GlassMenuController.shared.close()
                    store.settings.advancedMode = true
                    openSettings()
                }
                roundButton("Quit TrackpadTool", symbol: "power", id: "quit") { NSApp.terminate(nil) }
            }
        }
    }

    // MARK: Tiles

    private var header: some View {
        let on = store.settings.enabled
        return HStack(spacing: 8) {
            Button {
                store.settings.enabled.toggle()
            } label: {
                ZStack {
                    Circle().fill(on ? Color.white : Color.primary.opacity(0.12))
                    Image(systemName: "hand.raised.fingers.spread")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .help(on ? "Pause all gestures" : "Turn gestures back on")
            .accessibilityLabel("Gestures")
            .accessibilityValue(on ? "On" : "Off")
            VStack(alignment: .leading, spacing: 1) {
                Text("TrackpadTool").font(.system(size: 12, weight: .semibold))
                Text(on ? "Gestures on" : "Paused").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .frame(width: (listWidth - gap) / 2, height: unit)
        .opacity(state.contentShown ? 1 : 0)
        .menuGlass(in: Capsule())
        .glassEntrance(materialize: true)
        .glassMorph("header", in: glass)
    }

    private func rowTile(_ row: MoveRow) -> some View {
        let on = store.comboRowIsOn(row)
        let current = store.currentMove(row)
        return HStack(spacing: 8) {
            RowDot(row: row, on: on && store.settings.enabled) { store.setComboRow(row, on: !on) }
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.shortTitle(row)).font(.system(size: 12, weight: .semibold))
                Text(on ? (current?.name ?? "Custom") : "Off")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(width: wide, height: unit)
        .opacity(state.contentShown ? 1 : 0)
        .contentShape(Capsule())
        .onTapGesture { expand(row) }
        .menuGlass(interactive: true, in: Capsule())
        .glassEntrance(materialize: !state.morphing)
        .glassMorph("row.\(row.rawValue)", in: glass)
        .help("Choose a tile for \(row.title.lowercased())")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var comboTile: some View {
        let combos = MoveCatalog.combos
        let index = store.currentComboIndex
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x2")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.85)))
                Text("Combo").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(index.map { combos[$0].name } ?? "Your own")
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(index == nil ? "set by hand" : "ready combo")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            HStack {
                Spacer()
                Button { step(-1) } label: {
                    Image(systemName: "backward.fill").frame(width: 34, height: 26).contentShape(Rectangle())
                }
                .help("Previous combo")
                .accessibilityLabel("Previous combo")
                Spacer()
                Button { step(1) } label: {
                    Image(systemName: "forward.fill").frame(width: 34, height: 26).contentShape(Rectangle())
                }
                .help("Next combo")
                .accessibilityLabel("Next combo")
                Spacer()
            }
            .buttonStyle(.plain)
            .font(.system(size: 15))
        }
        .padding(14)
        .frame(width: wide, height: wide)
        .opacity(state.contentShown ? 1 : 0)
        .menuGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .glassEntrance(materialize: true)
        .glassMorph("combo", in: glass)
    }

    private func roundButton(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: unit, height: unit)
                .opacity(state.contentShown ? 1 : 0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .menuGlass(interactive: true, in: Circle())
        .glassEntrance(materialize: true)
        .glassMorph(id, in: glass)
        .help(title)
        .accessibilityLabel(title)
    }

    private var permissionNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(.orange)
            Text("Needs Accessibility permission").font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 0)
            Button("Fix…") { AX.requestTrust(); ConflictChecker.openAccessibilitySettings() }
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .frame(width: listWidth, height: 44)
        .opacity(state.contentShown ? 1 : 0)
        .glassSurface(.regular, tint: .orange, in: Capsule())
        .glassEntrance(materialize: true)
        .glassMorph("permission", in: glass)
    }

    // MARK: Actions

    private func expand(_ row: MoveRow) {
        state.morphing = true
        GlassMenuController.shared.animate(GlassMotion.open) { state.expanded = row }
    }

    private func collapse() {
        state.explained = nil
        state.morphing = true
        GlassMenuController.shared.animate(GlassMotion.close) { state.expanded = nil }
    }

    /// Loads the previous or next ready combo, asking first when it would
    /// replace rows you changed by hand.
    private func step(_ delta: Int) {
        let combos = MoveCatalog.combos
        guard !combos.isEmpty else { return }
        let i = store.currentComboIndex ?? (delta > 0 ? -1 : 0)
        let combo = combos[(i + delta + combos.count) % combos.count]
        let custom = store.customComboRows
        if !custom.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Load “\(combo.name)”?"
            alert.informativeText = "This replaces your changes in: \(custom.map { $0.title }.joined(separator: ", "))."
            alert.addButton(withTitle: "Load")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        withAnimation(.easeInOut(duration: 0.2)) { store.applyCombo(combo) }
        Log.breadcrumb("Glass menu: loaded a ready combo")
    }

    static func shortTitle(_ row: MoveRow) -> String {
        switch row {
        case .threeSwipes: return "3 fingers"
        case .fourSwipes: return "4 fingers"
        case .threeClick: return "3-finger click"
        case .fourClick: return "4-finger click"
        case .corners: return "Corners"
        }
    }
}

/// The on/off circle of a row: white with a blue gesture picture when on.
private struct RowDot: View {
    let row: MoveRow
    let on: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            ZStack {
                Circle().fill(on ? Color.white : Color.primary.opacity(0.12))
                GestureArt(row: row, muted: !on)
                    .frame(width: 30, height: 20)
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(on ? "On: click to leave these gestures to macOS" : "Off: click to switch on")
        .accessibilityLabel(row.title)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// A row grown into a panel: its picture and its tiles to pick from.
private struct GlassRowPanel: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = GlassMenuState.shared
    let row: MoveRow
    let close: () -> Void
    let openSettings: () -> Void

    var body: some View {
        let on = store.comboRowIsOn(row)
        let current = store.currentMove(row)
        let chosen = on ? current : store.rememberedMove(row)
        let moves = store.visibleTiles(for: row, keeping: chosen?.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                RowDot(row: row, on: on && store.settings.enabled) { store.setComboRow(row, on: !on) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title).font(.system(size: 14, weight: .semibold))
                    Text(on ? "On" : "Off — macOS handles these").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.primary.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help("Back")
                .accessibilityLabel("Back")
            }
            GestureArt(row: row, muted: !on)
                .frame(width: 150, height: 94)
                .frame(maxWidth: .infinity)
            VStack(spacing: 2) {
                ForEach(moves) { move in
                    tileRow(move, selected: on && move.id == current?.id)
                }
                if on && current == nil {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").frame(width: 16)
                        Text("Custom").font(.system(size: 13))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.1)))
                }
            }
            Divider().padding(.horizontal, 4)
            Button {
                NavigationModel.shared.pane = .combos
                openSettings()
            } label: {
                Text("More in Settings…").font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: full)
        .opacity(state.contentShown ? 1 : 0)
        .menuGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func tileRow(_ move: Move, selected: Bool) -> some View {
        let explaining = state.explained == move.id
        return HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .opacity(selected ? 1 : 0)
                .frame(width: 16)
            Text(move.name).font(.system(size: 13))
            Spacer()
            Button {
                if !explaining { state.explained = move.id }
            } label: {
                Image(systemName: "info.circle").foregroundStyle(explaining ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help("What this tile does")
            .accessibilityLabel("What \(move.name) does")
            .popover(isPresented: Binding(
                get: { explaining },
                set: { open in if !open && state.explained == move.id { state.explained = nil } }
            ), arrowEdge: .trailing) {
                MoveExplanation(row: row, move: move).environmentObject(store)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.primary.opacity(0.1) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture {
            store.applyMove(move)
            Log.breadcrumb("Glass menu: picked a tile")
            close()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    /// The menu's glass: regular (frosted) glass, like Control Center. It
    /// blurs what's behind it, so the text on it stays readable; clear glass
    /// left the background sharp and noisy.
    func menuGlass<S: InsettableShape>(interactive: Bool = false, in shape: S) -> some View {
        glassSurface(.regular, interactive: interactive, in: shape)
    }
}

extension SettingsStore {
    /// The ready combo the current setup matches, if any.
    var currentComboIndex: Int? {
        MoveCatalog.combos.firstIndex { combo in
            MoveRow.allCases.allSatisfy { row in
                if let id = combo.moves[row] {
                    return comboRowIsOn(row) && currentMove(row)?.id == id
                }
                return !comboRowIsOn(row)
            }
        }
    }
}

/// One row, like on the Combos page, made of two pieces of glass: the
/// gesture picture as its switch, and its tiles. Switching a row on, the
/// tiles pull out of the picture like a droplet (as the volume slider does);
/// switching it off, they melt back in. Click the chosen tile again for
/// what it does.
private struct GlassComboRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = GlassMenuState.shared
    let row: MoveRow
    let contentShown: Bool
    let glass: Namespace.ID

    private static let height: CGFloat = 76
    private static let button: CGFloat = 76
    /// The drop the tiles start as.
    private static let drop: CGFloat = 34

    var body: some View {
        let on = store.comboRowIsOn(row) && store.settings.enabled
        let current = store.currentMove(row)
        let chosen = store.comboRowIsOn(row) ? current : store.rememberedMove(row)
        let moves = store.visibleTiles(for: row, keeping: chosen?.id)
        let bud = state.budding.contains(row)
        // Melted: the container pulls shapes this far apart together, so the
        // drop and the button look like one piece of glass.
        GlassGroup(spacing: state.melted.contains(row) ? 44 : gap) {
        HStack(spacing: gap) {
            Button {
                flash()
                if store.comboRowIsOn(row) { meltIn() } else { splitOut() }
            } label: {
                let flashing = state.flashing == row
                GestureArt(row: row, muted: !on)
                    .padding(14)
                    .frame(width: Self.button, height: Self.height)
                    // On: lit white like Control Center, the gesture in blue.
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white)
                        .padding(4)
                        .opacity(on ? 1 : 0))
                    // Just clicked: a bright flash of light, like a pressed glass button.
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.white)
                        .blur(radius: 8)
                        .opacity(flashing ? 0.95 : 0)
                        .allowsHitTesting(false))
                    .scaleEffect(state.pressing == row ? 0.92 : (flashing ? 1.04 : 1))
                    .opacity(contentShown ? (on ? 1 : 0.6) : 0)
                    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .menuGlass(interactive: true, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .glassEntrance(materialize: true)
            .glassMorph("button.\(row.rawValue)", in: glass)
            .help(on ? "\(row.title): on. Click to leave these gestures to macOS"
                     : "\(row.title): off. Click to switch on")
            .accessibilityLabel(row.title)
            .accessibilityValue(on ? "On" : "Off")

            if on {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(moves) { move in
                                chip(move, selected: move.id == current?.id)
                            }
                            if current == nil {
                                Text("Custom")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    .background(Capsule().fill(Color.white))
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                    }
                }
                .padding(.horizontal, 12)
                // The drop: a small circle at first, then it turns into the row.
                .frame(width: bud ? Self.drop : listWidth - Self.button - gap,
                       height: bud ? Self.drop : Self.height, alignment: .leading)
                .clipped()
                .opacity(contentShown && !bud && !state.quiet.contains(row) ? 1 : 0)
                .menuGlass(in: RoundedRectangle(cornerRadius: bud ? Self.drop / 2 : 22, style: .continuous))
                // Pulled out of the picture: it melts from its neighbour.
                .glassEntrance(materialize: false)
                .glassMorph("tiles.\(row.rawValue)", in: glass)
            }
        }
        .frame(width: listWidth, height: Self.height, alignment: .leading)
        }
    }

    // MARK: The droplet split
    //
    // Animation principles: anticipation (the button dips in first), slow in
    // and slow out (soft springs), overlapping action (each stage starts
    // before the last one ends), squash and stretch (a small round drop that
    // stretches into the row), follow-through (a little overshoot as the join
    // thins and lets go) and secondary action (the text arrives last).

    /// Pace of the split: 1 = the first version. Appearing runs 30 % faster
    /// than the 0.9 that was tried next, disappearing 50 % faster.
    private static let paceIn = 0.9 * 1.3
    private static let paceOut = 0.9 * 1.5
    /// Very quick at the start, slowing down towards the end.
    private static func quickThenSlow(_ duration: Double) -> Animation {
        .timingCurve(0.1, 0.85, 0.25, 1, duration: duration)
    }

    private func later(_ seconds: Double, _ animation: Animation?, pace: Double,
                       _ change: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds / pace) {
            GlassMenuController.shared.animate((animation ?? .linear(duration: 0)).speed(pace), change)
        }
    }

    /// Switching on: a round drop swells out of the button while still
    /// joined to it, turns into the row of tiles, and the join slowly thins
    /// and lets go. The tile names then fade in, as the menu's content does.
    private func splitOut() {
        state.quiet.insert(row)
        later(0, .spring(response: 0.16, dampingFraction: 0.9), pace: Self.paceIn) { state.pressing = row }
        later(0.09, .spring(response: 0.42, dampingFraction: 0.55), pace: Self.paceIn) { state.pressing = nil }
        later(0.09, Self.quickThenSlow(0.2), pace: Self.paceIn) {
            state.melted.insert(row)
            state.budding.insert(row)
            store.setComboRow(row, on: true)
        }
        later(0.24, Self.quickThenSlow(0.6), pace: Self.paceIn) { _ = state.budding.remove(row) }
        later(0.56, .spring(response: 0.55, dampingFraction: 0.72), pace: Self.paceIn) { _ = state.melted.remove(row) }
        later(0.62, .easeOut(duration: 0.22), pace: Self.paceIn) { _ = state.quiet.remove(row) }
    }

    /// Switching off: the text goes first, the row flows back against the
    /// button, rounds into a drop and is swallowed; the button settles.
    private func meltIn() {
        later(0, .easeIn(duration: 0.12), pace: Self.paceOut) { _ = state.quiet.insert(row) }
        later(0, .spring(response: 0.16, dampingFraction: 0.9), pace: Self.paceOut) { state.pressing = row }
        later(0.1, .spring(response: 0.42, dampingFraction: 0.6), pace: Self.paceOut) { state.pressing = nil }
        later(0.08, .spring(response: 0.4, dampingFraction: 0.9), pace: Self.paceOut) { _ = state.melted.insert(row) }
        later(0.16, Self.quickThenSlow(0.45), pace: Self.paceOut) { _ = state.budding.insert(row) }
        later(0.5, Self.quickThenSlow(0.3), pace: Self.paceOut) { store.setComboRow(row, on: false) }
        later(0.95, nil, pace: Self.paceOut) {
            state.budding.remove(row)
            state.melted.remove(row)
            state.quiet.remove(row)
        }
    }

    /// A soft flash of white light on the button, then it fades.
    private func flash() {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : .easeOut(duration: 0.12)) { state.flashing = row }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            guard state.flashing == row else { return }
            withAnimation(still ? nil : .easeInOut(duration: 0.55)) { state.flashing = nil }
        }
    }

    private func chip(_ move: Move, selected: Bool) -> some View {
        let explaining = state.explained == move.id
        return Button {
            if selected {
                state.explained = explaining ? nil : move.id
            } else {
                state.explained = nil
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { store.applyMove(move) }
                Log.breadcrumb("Glass menu: picked a tile")
            }
        } label: {
            HStack(spacing: 4) {
                Text(move.name).font(.system(size: 12, weight: selected ? .semibold : .medium))
                if selected {
                    Image(systemName: "info.circle").font(.system(size: 11))
                }
            }
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(selected ? "Click again to see what it does" : move.summary)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .popover(isPresented: Binding(
            get: { explaining },
            set: { open in if !open && state.explained == move.id { state.explained = nil } }
        ), arrowEdge: .bottom) {
            MoveExplanation(row: row, move: move).environmentObject(store)
        }
    }
}
