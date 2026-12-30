import AppKit
import ApplicationServices
import SwiftUI

// MARK: - What to show (pure)

/// Where a window can go on one display, and the rules for showing it.
enum SnapSpotLayout {
    /// A display at least this many times as wide as it is high gets thirds.
    static let wideRatio: CGFloat = 2.0

    static func actions(for fullSize: CGSize) -> [ActionKind] {
        fullSize.height > 0 && fullSize.width / fullSize.height >= wideRatio
            ? [.snapLeftThird, .snapCenterThird, .snapRightThird]
            : [.snapLeft, .snapRight]
    }

    /// The spots for a display, exactly where the snap actions put a window.
    /// `area` is the usable part of the display (no menu bar or Dock).
    static func spots(fullSize: CGSize, area: CGRect, gap: CGFloat) -> [CGRect] {
        actions(for: fullSize).compactMap { WindowSnapper.place($0, in: area, gap: gap) }
    }

    /// Whether a point is on a display but outside its usable area: the menu
    /// bar or the Dock. Windows can reach underneath the Dock.
    static func isOnMenuBarOrDock(_ point: CGPoint, screen: CGRect, usable: CGRect) -> Bool {
        screen.contains(point) && !usable.contains(point)
    }

    /// Whether every ⌘, ⌥, ⌃ and ⇧ of the key is still down. A key without
    /// any (an F-key) relies on the release signal.
    static func modifiersHeld(required: CGEventFlags, current: CGEventFlags) -> Bool {
        current.contains(required.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]))
    }
}

// MARK: - Showing and hiding

/// Shows the snap spots while the key is held. Main thread only.
final class SnapSpots {
    static let shared = SnapSpots()

    private let overlay = SnapSpotsOverlay()
    /// The key is down: further presses are key repeats.
    private var held = false
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    private init() {}

    func press(_ key: Shortcut) {
        guard !held else { return }
        held = true
        guard let window = pickedWindow() else { return }
        overlay.show(outline: window)
        watch(key.flags)
    }

    func release() {
        held = false
        hide()
    }

    private func hide() {
        timer?.invalidate()
        timer = nil
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        overlay.hide()
    }

    /// The frame (top-left coordinates) of the normal window under the
    /// pointer, or nil when nothing should show.
    private func pickedWindow() -> CGRect? {
        guard AX.isTrusted else { return nil }
        let mouse = NSEvent.mouseLocation
        // Our own menus and notices float above other apps' windows.
        if NSApp.windows.contains(where: { $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(mouse) }) {
            return nil
        }
        if NSScreen.screens.contains(where: {
            SnapSpotLayout.isOnMenuBarOrDock(mouse, screen: $0.frame, usable: $0.visibleFrame)
        }) { return nil }
        guard case .window(let window, let pid) = AX.windowUnderPointer(),
              !coveredAtPointer(pid),
              AX.bool(window, "AXFullScreen") != true else { return nil }
        return WindowSnapper.frame(of: window)
    }

    /// Something else is on top at the pointer (a Dock or menu bar that slid
    /// into view, another app's floating dialog), or it's a sheet.
    private func coveredAtPointer(_ pid: pid_t) -> Bool {
        guard let point = CGEvent(source: nil)?.location else { return true }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let element = hit else { return false }
        // Judge by the containing window or sheet: web pages can belong to
        // a helper process, while their window belongs to the app.
        let top = related(element, kAXTopLevelUIElementAttribute) ?? related(element, kAXWindowAttribute) ?? element
        let roles = [element, top].compactMap { AX.string($0, kAXRoleAttribute as String) }
        let blocked = [kAXSheetRole as String, kAXMenuBarRole as String, kAXMenuBarItemRole as String]
        if roles.contains(where: blocked.contains) { return true }
        var owner: pid_t = 0
        return AXUIElementGetPid(top, &owner) == .success && owner != pid
    }

    private func related(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    /// While shown: notice let-go keys, sleep, lock and display changes.
    private func watch(_ required: CGEventFlags) {
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            let current = CGEventSource.flagsState(.combinedSessionState)
            if !SnapSpotLayout.modifiersHeld(required: required, current: current) { self?.release() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let workspace = NSWorkspace.shared.notificationCenter
        // The release may never arrive after these.
        observe(workspace, NSWorkspace.willSleepNotification) { [weak self] in self?.release() }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.release() }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.release() }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { [weak self] in
            self?.release()
        }
        // The key may still be down here: stay hidden until it's pressed again.
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in self?.hide() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.hide() }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ then: @escaping () -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in then() }))
    }
}

// MARK: - Overlay

/// One see-through panel per display, made when shown and let go after.
private final class SnapSpotsOverlay {
    private static let fade: TimeInterval = 0.15
    private var panels: [NSPanel] = []

    /// `outline` is the picked window's frame in Accessibility coordinates.
    func show(outline: CGRect) {
        hide()
        for screen in NSScreen.screens {
            // Everything in top-left coordinates, then relative to this display.
            let full = WindowSnapper.axRect(fromCocoa: screen.frame)
            let area = WindowSnapper.axRect(fromCocoa: screen.visibleFrame)
            let local = { (r: CGRect) in r.offsetBy(dx: -full.minX, dy: -full.minY) }
            let spots = SnapSpotLayout.spots(fullSize: full.size, area: area, gap: WindowSnapper.gap).map(local)
            let view = SnapSpotsView(size: full.size, spots: spots, outline: local(outline))

            let p = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            // Above normal windows and the Dock.
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            p.animationBehavior = .none
            p.contentView = NSHostingView(rootView: view)
            p.setFrame(screen.frame, display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            panels.append(p)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            for p in panels { p.animator().alphaValue = 1 }
        }
    }

    func hide() {
        guard !panels.isEmpty else { return }
        let old = panels
        panels = []
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            for p in old { p.animator().alphaValue = 0 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fade) {
            for p in old {
                p.orderOut(nil)
                p.contentView = nil
            }
        }
    }
}

private struct SnapSpotsView: View {
    let size: CGSize
    let spots: [CGRect]
    let outline: CGRect

    private var accent: Color { Color(nsColor: .controlAccentColor) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(spots.indices, id: \.self) { i in
                spot.frame(width: spots[i].width, height: spots[i].height)
                    .offset(x: spots[i].minX, y: spots[i].minY)
            }
            // The picked window: a thinner line that glows outward, no fill.
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(accent, lineWidth: 1.5)
                .shadow(color: accent, radius: 5)
                .frame(width: outline.width, height: outline.height)
                .offset(x: outline.minX, y: outline.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// A very faint fill and a soft glow along the inside of the edge, so
    /// the windows behind stay readable.
    private var spot: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack {
            shape.fill(accent.opacity(0.07))
            shape.strokeBorder(accent.opacity(0.8), lineWidth: 12).blur(radius: 9)
            shape.strokeBorder(accent.opacity(0.9), lineWidth: 3)
        }
        .clipShape(shape)
    }
}
