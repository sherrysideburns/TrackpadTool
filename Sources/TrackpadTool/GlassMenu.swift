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
    /// Rows in the middle of switching on or off.
    /// Keyed by a row's rawValue, or "group." + a gesture group's rawValue
    /// (TipTap, edge swipes, force press), so they share one motion.
    @Published var animating: Set<String> = []
    /// While animating: whether the row's tiles are shown at all.
    @Published var visual: [String: Bool] = [:]
    /// While animating: tiles slid out of the button (else still under it).
    @Published var out: Set<String> = []
    /// While animating: the tile names are visible.
    @Published var named: Set<String> = []
    /// Direction of the last combo step, for the name's slide.
    @Published var comboStep = 1

    // MARK: Row motion, shared by the row buttons, the gestures switch and
    // the combo arrows.

    private func animate(_ animation: Animation, _ change: () -> Void) {
        GlassMenuController.shared.animate(animation, change)
    }

    /// Puts a row's tiles right under its button, unseen, ready to slide out.
    func tuck(_ row: String) {
        animating.insert(row)
        out.remove(row)
        named.remove(row)
        visual[row] = true
    }

    /// The tiles slide out from under the button in one spring (about
    /// 0.5 s); the names fade in on the way. `commit` runs at the end.
    func slideOut(_ row: String, after delay: Double = 0, autoFinish: Bool = true,
                  commit: (() -> Void)? = nil) {
        tuck(row)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.001) {
            self.animate(.spring(response: 0.45, dampingFraction: 0.82)) { _ = self.out.insert(row) }
            self.animate(.easeOut(duration: 0.18).delay(0.27)) { _ = self.named.insert(row) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.55) {
            commit?()
            if autoFinish { self.finish(row) }
        }
    }

    /// The same motion back, faster (about 0.3 s): names first, then the
    /// tiles slide under the button.
    func slideIn(_ row: String, after delay: Double = 0, autoFinish: Bool = true,
                 commit: (() -> Void)? = nil) {
        animating.insert(row)
        out.insert(row)
        named.insert(row)
        visual[row] = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.animate(.easeIn(duration: 0.07)) { _ = self.named.remove(row) }
            self.animate(.spring(response: 0.26, dampingFraction: 0.9).delay(0.03)) { _ = self.out.remove(row) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.3) {
            self.visual[row] = false
            commit?()
            if autoFinish { self.finish(row) }
        }
    }

    func finish(_ row: String) {
        animating.remove(row)
        visual[row] = nil
        out.remove(row)
        named.remove(row)
    }

    // A row's key is its rawValue.
    func tuck(_ row: MoveRow) { tuck(row.rawValue) }
    func slideOut(_ row: MoveRow, after delay: Double = 0, autoFinish: Bool = true, commit: (() -> Void)? = nil) {
        slideOut(row.rawValue, after: delay, autoFinish: autoFinish, commit: commit)
    }
    func slideIn(_ row: MoveRow, after delay: Double = 0, autoFinish: Bool = true, commit: (() -> Void)? = nil) {
        slideIn(row.rawValue, after: delay, autoFinish: autoFinish, commit: commit)
    }
    func finish(_ row: MoveRow) { finish(row.rawValue) }

    static func key(_ group: GestureGroup) -> String { "group." + group.rawValue }
}

private final class GlassMenuWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class GlassMenuController {
    static let shared = GlassMenuController()

    /// Room for the grid, the grown row panel and the glass shadow; in
    /// Advanced mode for the list of every gesture.
    static func size(advanced: Bool) -> NSSize {
        NSSize(width: listWidth + glassMargin * 2, height: advanced ? 800 : 740)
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
            // In Advanced mode the top bar, the scrolling rows and the
            // buttons each get their own glass layer, side by side: glass
            // layers inside each other stopped the rows from animating.
            glassLayer(!state.advanced) {
                if state.isShown {
                    VStack(spacing: gap) {
                        if !status.accessibilityTrusted { permissionNotice }
                        tilesOrPanel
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
    private func glassLayer<C: View>(_ on: Bool, @ViewBuilder _ content: () -> C) -> some View {
        if on { GlassGroup(spacing: gap) { content() } } else { content() }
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
            glassLayer(state.advanced) {
                HStack(spacing: gap) {
                    header.frame(maxWidth: .infinity)
                    comboBar
                }
            }
            if state.advanced {
                // Advanced mode: every gesture, on glass under its row.
                // Its own glass layer, so the bubbles stay inside the scroll
                // area (not over the top bar or the buttons) and only this
                // part is redrawn while scrolling.
                ScrollView(.vertical, showsIndicators: false) {
                    GlassGroup(spacing: gap) {
                    VStack(spacing: gap) {
                        ForEach(MoveRow.main) { row in
                            GlassComboRow(row: row, contentShown: state.contentShown, glass: glass,
                                          settings: true, openSettings: openSettings)
                        }
                        ForEach(extraGroups) { group in
                            gestureGlass(group, group.gestures.filter { !inRows.contains($0) })
                        }
                    }
                    .padding(.vertical, 18)
                    // Room for the glass shadow on the sides, so it isn't cut off.
                    .padding(.horizontal, glassMargin)
                    }
                }
                .frame(width: listWidth + glassMargin * 2, height: advancedScrollHeight)
                // Fades into the background at the top and bottom, no hard edge.
                .mask(VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 22)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 22)
                })
                .padding(.horizontal, -glassMargin)
            } else {
                ForEach(MoveRow.main) { row in
                    GlassComboRow(row: row, contentShown: state.contentShown, glass: glass)
                }
            }
            glassLayer(state.advanced) {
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
        .frame(width: listWidth)
    }

    private var inRows: Set<Gesture> { Set(MoveRow.main.flatMap(\.gestures)) }

    /// Gesture groups with gestures that no row covers (TipTap, edges, force press).
    private var extraGroups: [GestureGroup] {
        let covered = inRows
        return GestureGroup.allCases.filter { group in
            group.gestures.contains { !covered.contains($0) }
        }
    }

    /// Room for the rows and their gestures between the top bar and the buttons.
    private var advancedScrollHeight: CGFloat {
        GlassMenuController.size(advanced: true).height - glassMargin * 2 - unit - 44 - gap * 2
    }

    /// A gesture group without tiles (TipTap, edges, force press): a
    /// button and a bubble with the same motion as the rows.
    private func gestureGlass(_ group: GestureGroup, _ gestures: [Gesture]) -> some View {
        GlassGroupRow(group: group, gestures: gestures, contentShown: state.contentShown,
                      glass: glass, openSettings: openSettings)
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
                let name = index.map { combos[$0].name } ?? "Your own"
                ZStack {
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .id(name)
                        .transition(.asymmetric(
                            insertion: .move(edge: state.comboStep > 0 ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: state.comboStep > 0 ? .leading : .trailing).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity)
                .clipped()
                Text("Combo").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            Button { step(1) } label: {
                Image(systemName: "forward.fill").frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .help("Next combo")
            .accessibilityLabel("Next combo")
        }
        .buttonStyle(GlassPress())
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
                toggleGestures()
            } label: {
                ZStack {
                    Circle().fill(on ? Color.white : Color.primary.opacity(0.12))
                    Image(systemName: "hand.raised.fingers.spread")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(GlassPress())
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
        .buttonStyle(GlassPress())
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

    /// Pausing: every row's tiles slide back under their button, one after
    /// the other. Turning back on: they slide out again, one after the other.
    private func toggleGestures() {
        // The rows that are on, and in Advanced mode the groups that are on
        // (TipTap, edge swipes, force press), all in one wave.
        var keys = MoveRow.main.filter { store.comboRowIsOn($0) }.map(\.rawValue)
        if state.advanced {
            keys += extraGroups.filter { store.groupIsOn($0) }.map(GlassMenuState.key)
        }
        guard state.animating.isEmpty, !keys.isEmpty else {
            withAnimation(.easeInOut(duration: 0.25)) { store.settings.enabled.toggle() }
            return
        }
        let stagger = 0.04
        if store.settings.enabled {
            for (i, key) in keys.enumerated() {
                state.slideIn(key, after: Double(i) * stagger, autoFinish: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 + Double(keys.count - 1) * stagger) {
                withAnimation(.easeInOut(duration: 0.25)) { store.settings.enabled = false }
                keys.forEach { state.finish($0) }
            }
        } else {
            keys.forEach { state.tuck($0) }
            withAnimation(.easeInOut(duration: 0.25)) { store.settings.enabled = true }
            for (i, key) in keys.enumerated() {
                state.slideOut(key, after: Double(i) * stagger)
            }
        }
    }

    /// Loads the previous or next ready combo, asking first when it would
    /// replace rows you changed by hand. Rows that go off slide in first;
    /// rows that come on slide out after; the name slides the way you step.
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
        guard state.animating.isEmpty else { return }
        state.comboStep = delta
        let enabled = store.settings.enabled
        let before = Set(MoveRow.main.filter { store.comboRowIsOn($0) })
        let after = Set(MoveRow.main.filter { combo.moves[$0] != nil })
        let goingOff = enabled ? MoveRow.main.filter { before.contains($0) && !after.contains($0) } : []
        let comingOn = enabled ? MoveRow.main.filter { !before.contains($0) && after.contains($0) } : []
        for row in goingOff { state.slideIn(row, autoFinish: false) }
        let wait = goingOff.isEmpty ? 0 : 0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            comingOn.forEach(state.tuck)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { store.applyCombo(combo) }
            goingOff.forEach(state.finish)
            for (i, row) in comingOn.enumerated() {
                state.slideOut(row, after: Double(i) * 0.04)
            }
        }
        Log.breadcrumb("Glass menu: loaded a ready combo")
    }

    static func shortTitle(_ row: MoveRow) -> String {
        switch row {
        case .threeSwipes: return "3 fingers"
        case .fourSwipes: return "4 fingers"
        case .threeClick: return "3-finger click"
        case .fourClick: return "4-finger click"
        case .corners: return "Corners"
        case .tipTap: return "TipTap"
        case .edgeSwipes: return "Edges"
        case .forcePress: return "Force press"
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
            MoveRow.main.allSatisfy { row in
                if let id = combo.moves[row] {
                    return comboRowIsOn(row) && currentMove(row)?.id == id
                }
                return !comboRowIsOn(row)
            }
        }
    }
}

/// One row, like on the Combos page, made of two pieces of glass: the
/// gesture picture as its switch, and its tiles. Switching on, the tiles
/// slide out from under the button in one smooth motion; the glass melts
/// them together while they move and lets them part at the end, and the
/// names fade in on the way. Switching off is the same motion back, faster.
/// The change is saved once the motion is done, so it doesn't stutter.
private struct GlassComboRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = GlassMenuState.shared
    let row: MoveRow
    let contentShown: Bool
    let glass: Namespace.ID
    /// Advanced mode: the row's gestures on a second bubble under it, which
    /// comes out of the button and goes back in just like the tiles.
    var settings = false
    var openSettings: () -> Void = {}
    /// For the white selection that glides from tile to tile.
    @Namespace private var selection

    private static let height: CGFloat = 76
    private static let button: CGFloat = 76
    private static var tilesWidth: CGFloat { listWidth - button - gap }

    var body: some View {
        let storedOn = store.comboRowIsOn(row) && store.settings.enabled
        let key = row.rawValue
        let animating = state.animating.contains(key)
        let shown = animating ? (state.visual[key] ?? false) : storedOn
        let isOut = !animating || state.out.contains(key)
        let named = !animating || state.named.contains(key)
        // The button is lit while its tiles are out.
        let lit = animating ? state.out.contains(key) : storedOn
        let current = store.currentMove(row)
        let chosen = store.comboRowIsOn(row) ? current : store.rememberedMove(row)
        let moves = store.visibleTiles(for: row, keeping: chosen?.id)

        // Advanced mode: no tiles, the row's gestures on the bubble instead.
        let bubbleHeight = settings ? listBubbleHeight : Self.height
        ZStack(alignment: .topLeading) {
            if shown {
                Group {
                    if settings {
                        gestureBubble(moves: moves, current: current)
                    } else {
                        tiles(moves: moves, current: current)
                    }
                }
                    // Full size inside, so nothing reflows while it grows.
                    .frame(width: Self.tilesWidth, height: bubbleHeight, alignment: .topLeading)
                    .opacity(contentShown && named ? 1 : 0)
                    .frame(width: isOut ? Self.tilesWidth : Self.button,
                           height: isOut ? bubbleHeight : Self.height, alignment: .topLeading)
                    .clipped()
                    .menuGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .glassEntrance(materialize: false)
                    .glassMorph("tiles.\(row.rawValue)", in: glass)
                    // Starts right under the button, ends beside it.
                    .offset(x: isOut ? Self.button + gap : 0)
            }
            Button {
                if store.comboRowIsOn(row) { switchOff() } else { switchOn() }
            } label: {
                GestureArt(row: row, muted: !lit)
                    .padding(14)
                    .frame(width: Self.button, height: Self.height)
                    // On: lit white like Control Center, the gesture in blue.
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white)
                        .padding(4)
                        .opacity(lit ? 1 : 0))
                    .opacity(contentShown ? (lit ? 1 : 0.6) : 0)
                    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .menuGlass(interactive: true, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .glassEntrance(materialize: true)
            .glassMorph("button.\(row.rawValue)", in: glass)
            .help(lit ? "\(row.title): on. Click to leave these gestures to macOS"
                      : "\(row.title): off. Click to switch on")
            .accessibilityLabel(row.title)
            .accessibilityValue(lit ? "On" : "Off")
        }
        // The row makes room for a taller bubble in the same spring.
        .frame(width: listWidth,
               height: shown && isOut ? max(bubbleHeight, Self.height) : Self.height,
               alignment: .topLeading)
    }

    private func needsSetup(_ g: Gesture) -> Bool {
        let c = store.globalConfig(for: g)
        return (c.kind == .keyboardShortcut && c.shortcut == nil)
            || (c.kind == .openApp && c.appPath == nil && c.appID == nil)
    }

    private var settingsHeight: CGFloat {
        let gestures = row.gestures
        return CGFloat(gestures.count) * 31 + CGFloat(gestures.filter(needsSetup).count) * 18 + 8
    }

    private var listBubbleHeight: CGFloat { max(Self.height, settingsHeight + 26) }

    /// Advanced mode: the row's title, a small menu to load a set, and its
    /// gestures one by one.
    private func gestureBubble(moves: [Move], current: Move?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(row.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                GlassSetMenu(row: row)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            gestureList
        }
    }

    private var gestureList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(row.gestures.enumerated()), id: \.offset) { index, gesture in
                if index > 0 { Divider().padding(.leading, 38).opacity(0.5) }
                MenuGestureRow(gesture: gesture, scope: nil, openSettings: openSettings)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.vertical, 4)
    }

    private func tiles(moves: [Move], current: Move?) -> some View {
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
    }

    // MARK: Switching

    private func switchOn() {
        guard store.settings.enabled else { store.setComboRow(row, on: true); return }
        guard !state.animating.contains(row.rawValue) else { return }
        state.slideOut(row) { store.setComboRow(row, on: true) }
    }

    private func switchOff() {
        guard store.settings.enabled else { store.setComboRow(row, on: false); return }
        guard !state.animating.contains(row.rawValue) else { return }
        state.slideIn(row) { store.setComboRow(row, on: false) }
    }

    private func chip(_ move: Move, selected: Bool) -> some View {
        let explaining = state.explained == move.id
        return Button {
            if selected {
                state.explained = explaining ? nil : move.id
            } else {
                state.explained = nil
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { store.applyMove(move) }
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
            .background(
                ZStack {
                    Capsule().fill(Color.white.opacity(0.12))
                    if selected {
                        Capsule().fill(Color.white)
                            .matchedGeometryEffect(id: "selected", in: selection)
                    }
                })
            .contentShape(Capsule())
        }
        .buttonStyle(GlassPress())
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

/// A press that gives a little: the control dips in while held and springs
/// back when let go.
struct GlassPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A gesture group without tiles (TipTap, edge swipes, force press) in
/// Advanced mode: its picture is the button, lit white when on, and its
/// gestures slide out from under it on a bubble, in exactly the motion of a
/// row (GlassComboRow), sharing GlassMenuState's slide state.
private struct GlassGroupRow: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var state = GlassMenuState.shared
    let group: GestureGroup
    let gestures: [Gesture]
    let contentShown: Bool
    let glass: Namespace.ID
    let openSettings: () -> Void

    private static let button: CGFloat = 76
    private static var bubbleWidth: CGFloat { listWidth - button - gap }

    private var key: String { GlassMenuState.key(group) }

    private var bubbleHeight: CGFloat {
        let setup = gestures.filter { g in
            let c = store.globalConfig(for: g)
            return (c.kind == .keyboardShortcut && c.shortcut == nil)
                || (c.kind == .openApp && c.appPath == nil && c.appID == nil)
        }.count
        return max(Self.button, CGFloat(gestures.count) * 31 + CGFloat(setup) * 18 + 8 + 26)
    }

    var body: some View {
        let storedOn = store.groupIsOn(group) && store.settings.enabled
        let animating = state.animating.contains(key)
        let shown = animating ? (state.visual[key] ?? false) : storedOn
        let isOut = !animating || state.out.contains(key)
        let named = !animating || state.named.contains(key)
        let lit = animating ? state.out.contains(key) : storedOn
        let height = bubbleHeight

        ZStack(alignment: .topLeading) {
            if shown {
                list
                    // Full size inside, so nothing reflows while it grows.
                    .frame(width: Self.bubbleWidth, height: height, alignment: .topLeading)
                    .opacity(contentShown && named ? 1 : 0)
                    .frame(width: isOut ? Self.bubbleWidth : Self.button,
                           height: isOut ? height : Self.button, alignment: .topLeading)
                    .clipped()
                    .menuGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .glassEntrance(materialize: false)
                    .glassMorph("tiles.\(key)", in: glass)
                    // Starts right under the button, ends beside it.
                    .offset(x: isOut ? Self.button + gap : 0)
            }
            Button {
                if store.groupIsOn(group) && store.settings.enabled { switchOff() } else { switchOn() }
            } label: {
                GestureArt(gestures.first ?? .threeClick, muted: !lit)
                    .padding(14)
                    .frame(width: Self.button, height: Self.button)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white)
                        .padding(4)
                        .opacity(lit ? 1 : 0))
                    .opacity(contentShown ? (lit ? 1 : 0.6) : 0)
                    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .menuGlass(interactive: true, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .glassEntrance(materialize: true)
            .glassMorph("button.\(key)", in: glass)
            .help(lit ? "\(group.title): on. Click to leave these gestures to macOS"
                      : "\(group.title): off. Click to switch on")
            .accessibilityLabel(group.title)
            .accessibilityValue(lit ? "On" : "Off")
        }
        .frame(width: listWidth,
               height: shown && isOut ? height : Self.button,
               alignment: .topLeading)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(group.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let row = MoveRow(group: group) { GlassSetMenu(row: row) }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            ForEach(Array(gestures.enumerated()), id: \.offset) { index, gesture in
                if index > 0 { Divider().padding(.leading, 38).opacity(0.5) }
                MenuGestureRow(gesture: gesture, scope: nil, openSettings: openSettings)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.vertical, 4)
    }

    private func switchOn() {
        guard store.settings.enabled else { store.setGroup(group, on: true); return }
        guard !state.animating.contains(key) else { return }
        state.slideOut(key) { store.setGroup(group, on: true) }
    }

    private func switchOff() {
        guard !state.animating.contains(key) else { return }
        state.slideIn(key) { store.setGroup(group, on: false) }
    }
}

/// The small "Load a set" menu on a bubble: the row's sets in groups
/// (built in, yours, imported), the same list as on the Combos page.
private struct GlassSetMenu: View {
    @EnvironmentObject var store: SettingsStore
    let row: MoveRow

    var body: some View {
        let current = store.currentMove(row)
        Menu {
            ForEach(store.setGroups(for: row, keeping: current?.id), id: \.title) { group in
                Section(group.title) {
                    ForEach(group.moves) { move in
                        Button((move.id == current?.id ? "✓ " : "") + move.name) {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { store.applyMove(move) }
                        }
                    }
                }
            }
        } label: {
            Text(current?.name ?? "Custom").font(.system(size: 11))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .controlSize(.small)
        .help("Load a set for \(row.title.lowercased())")
    }
}
