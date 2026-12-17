import AppKit
import SwiftUI

// Short confirmation bubble (e.g. "Combo loaded"), shown near the bottom of
// the screen for about a second: a pill of dark glass that forms out of thin
// air, then its icon and text; leaving, the reverse. A new message while it
// shows updates it in place.

final class GlassHUD {
    static let shared = GlassHUD()

    final class Model: ObservableObject {
        @Published var symbol = ""
        @Published var text = ""
        @Published var isShown = false
        @Published var contentShown = false
    }

    private let model = Model()
    private var panel: NSPanel?
    private var token = 0
    private static let size = NSSize(width: 560, height: 64 + glassMargin * 2)

    private init() {}

    func show(symbol: String, text: String) {
        let panel = makePanel()
        token += 1
        let mine = token
        let wasShown = model.isShown && panel.isVisible
        withAnimation(.easeInOut(duration: 0.15)) {
            model.symbol = symbol
            model.text = text
        }
        if !wasShown {
            place(panel)
            panel.orderFrontRegardless()
            animate(GlassMotion.appear) { self.model.isShown = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                guard let self = self, self.token == mine else { return }
                self.animate(.easeOut(duration: 0.2)) { self.model.contentShown = true }
            }
        } else {
            model.contentShown = true
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text,
                                        .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let self = self, self.token == mine else { return }
            self.animate(.easeIn(duration: 0.1)) { self.model.contentShown = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                guard self.token == mine else { return }
                self.animate(GlassMotion.close) { self.model.isShown = false }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard self.token == mine else { return }
                self.panel?.orderOut(nil)
            }
            // Let the window and its glass go after a while (memory first).
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                guard self.token == mine else { return }
                self.panel?.contentView = nil
                self.panel = nil
            }
        }
    }

    private func animate(_ animation: Animation, _ change: () -> Void) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : animation, change)
    }

    private func makePanel() -> NSPanel {
        if let p = panel { return p }
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .popUpMenu
        prepareGlassPanel(p)
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = NSHostingView(rootView: HUDView(model: model).environment(\.colorScheme, .dark))
        panel = p
        return p
    }

    private func place(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = Self.size
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + frame.height * 0.14,
                              width: size.width, height: size.height), display: true)
    }
}

private struct HUDView: View {
    @ObservedObject var model: GlassHUD.Model

    var body: some View {
        GlassGroup {
            if model.isShown {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Color.white)
                        Image(systemName: model.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .frame(width: 36, height: 36)
                    Text(model.text)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
                .padding(.leading, 12)
                .padding(.trailing, 20)
                .frame(height: 60)
                .opacity(model.contentShown ? 1 : 0)
                .glassSurface(in: Capsule())
                .glassEntrance(materialize: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
