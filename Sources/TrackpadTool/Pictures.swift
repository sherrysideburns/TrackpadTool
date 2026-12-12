import AppKit
import SwiftUI

// MARK: - Gesture pictures
//
// A small trackpad with the fingers on it and what they do: arrows for a
// swipe, a dashed ring for a click, the corners for corner clicks. Drawn,
// not image files, so they stay sharp and follow light and dark mode.

struct GestureArt: View {
    enum Dir { case up, down, left, right }

    enum Mark {
        case swipe([Dir])
        case click
        case tipTap(Dir)
        case edge(Dir)
        case corners([Corner])
        case force(Corner?)
    }

    let fingers: Int
    let mark: Mark
    /// Grey instead of the accent colour (inside the on/off button).
    var muted = false
    let label: String

    init(fingers: Int, mark: Mark, muted: Bool = false, label: String) {
        self.fingers = fingers
        self.mark = mark
        self.muted = muted
        self.label = label
    }

    /// One gesture, with only its own direction or corner marked.
    init(_ g: Gesture, muted: Bool = false) {
        let label = g.fullTitle
        switch g {
        case .threeSwipeUp: self.init(fingers: 3, mark: .swipe([.up]), muted: muted, label: label)
        case .threeSwipeDown: self.init(fingers: 3, mark: .swipe([.down]), muted: muted, label: label)
        case .threeSwipeLeft: self.init(fingers: 3, mark: .swipe([.left]), muted: muted, label: label)
        case .threeSwipeRight: self.init(fingers: 3, mark: .swipe([.right]), muted: muted, label: label)
        case .threeClick: self.init(fingers: 3, mark: .click, muted: muted, label: label)
        case .fourSwipeUp: self.init(fingers: 4, mark: .swipe([.up]), muted: muted, label: label)
        case .fourSwipeDown: self.init(fingers: 4, mark: .swipe([.down]), muted: muted, label: label)
        case .fourSwipeLeft: self.init(fingers: 4, mark: .swipe([.left]), muted: muted, label: label)
        case .fourSwipeRight: self.init(fingers: 4, mark: .swipe([.right]), muted: muted, label: label)
        case .fourClick: self.init(fingers: 4, mark: .click, muted: muted, label: label)
        case .tipTapLeft: self.init(fingers: 2, mark: .tipTap(.left), muted: muted, label: label)
        case .tipTapRight: self.init(fingers: 2, mark: .tipTap(.right), muted: muted, label: label)
        case .edgeLeft: self.init(fingers: 2, mark: .edge(.left), muted: muted, label: label)
        case .edgeRight: self.init(fingers: 2, mark: .edge(.right), muted: muted, label: label)
        case .edgeTop: self.init(fingers: 2, mark: .edge(.up), muted: muted, label: label)
        case .edgeBottom: self.init(fingers: 2, mark: .edge(.down), muted: muted, label: label)
        case .cornerTopLeft: self.init(fingers: 1, mark: .corners([.topLeft]), muted: muted, label: label)
        case .cornerTopRight: self.init(fingers: 1, mark: .corners([.topRight]), muted: muted, label: label)
        case .cornerBottomLeft: self.init(fingers: 1, mark: .corners([.bottomLeft]), muted: muted, label: label)
        case .cornerBottomRight: self.init(fingers: 1, mark: .corners([.bottomRight]), muted: muted, label: label)
        case .forcePress: self.init(fingers: 1, mark: .force(nil), muted: muted, label: label)
        case .forceTopLeft: self.init(fingers: 1, mark: .force(.topLeft), muted: muted, label: label)
        case .forceTopRight: self.init(fingers: 1, mark: .force(.topRight), muted: muted, label: label)
        case .forceBottomLeft: self.init(fingers: 1, mark: .force(.bottomLeft), muted: muted, label: label)
        case .forceBottomRight: self.init(fingers: 1, mark: .force(.bottomRight), muted: muted, label: label)
        }
    }

    /// A whole combo row: every direction (swipes), the click, or all corners.
    init(row: MoveRow, muted: Bool = false) {
        switch row {
        case .threeSwipes: self.init(fingers: 3, mark: .swipe([.up, .down, .left, .right]), muted: muted, label: row.title)
        case .fourSwipes: self.init(fingers: 4, mark: .swipe([.up, .down, .left, .right]), muted: muted, label: row.title)
        case .threeClick: self.init(fingers: 3, mark: .click, muted: muted, label: row.title)
        case .fourClick: self.init(fingers: 4, mark: .click, muted: muted, label: row.title)
        case .corners: self.init(fingers: 1, mark: .corners(Corner.allCases), muted: muted, label: row.title)
        }
    }

    var body: some View {
        let accent = muted ? Color.secondary : Color.accentColor
        Canvas { ctx, size in
            // Designed on a 200 × 124 grid, scaled to fit.
            let k = min(size.width / 200, size.height / 124)
            ctx.translateBy(x: (size.width - 200 * k) / 2, y: (size.height - 124 * k) / 2)
            ctx.scaleBy(x: k, y: k)
            paint(&ctx, accent: accent)
        }
        .aspectRatio(200 / 124, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private func paint(_ ctx: inout GraphicsContext, accent: Color) {
        let frame = Color.secondary.opacity(0.6)
        let fingerFill = accent.opacity(0.55)
        ctx.stroke(Path(roundedRect: CGRect(x: 20, y: 10, width: 160, height: 104), cornerRadius: 12),
                   with: .color(frame), lineWidth: 3)
        let pts = Self.fingerPoints(fingers)
        switch mark {
        case .swipe(let dirs):
            Self.dots(&ctx, pts, fingerFill)
            let minX = pts.map(\.x).min() ?? 100, maxX = pts.map(\.x).max() ?? 100
            for d in dirs {
                switch d {
                case .up: Self.arrow(&ctx, CGPoint(x: 100, y: 46), CGPoint(x: 100, y: 20), accent)
                case .down: Self.arrow(&ctx, CGPoint(x: 100, y: 78), CGPoint(x: 100, y: 104), accent)
                case .left: Self.arrow(&ctx, CGPoint(x: minX - 13, y: 62), CGPoint(x: 34, y: 62), accent)
                case .right: Self.arrow(&ctx, CGPoint(x: maxX + 13, y: 62), CGPoint(x: 166, y: 62), accent)
                }
            }
        case .click:
            Self.dots(&ctx, pts, fingerFill)
            let rx: CGFloat = fingers >= 4 ? 38 : 31
            ctx.stroke(Path(ellipseIn: CGRect(x: 100 - rx, y: 38, width: rx * 2, height: 48)),
                       with: .color(accent), style: StrokeStyle(lineWidth: 3, dash: [5, 5]))
        case .tipTap(let side):
            // One finger rests, the other taps beside it.
            Self.dots(&ctx, [CGPoint(x: 100, y: 62)], Color.secondary.opacity(0.5))
            let x: CGFloat = side == .left ? 72 : 128
            Self.dots(&ctx, [CGPoint(x: x, y: 62)], accent)
            ctx.stroke(Path(ellipseIn: CGRect(x: x - 14, y: 48, width: 28, height: 28)),
                       with: .color(accent), style: StrokeStyle(lineWidth: 2.5, dash: [4, 4]))
        case .edge(let side):
            // Two fingers come in from the edge.
            switch side {
            case .left:
                Self.dots(&ctx, [CGPoint(x: 36, y: 55), CGPoint(x: 36, y: 69)], fingerFill)
                Self.arrow(&ctx, CGPoint(x: 48, y: 62), CGPoint(x: 96, y: 62), accent)
            case .right:
                Self.dots(&ctx, [CGPoint(x: 164, y: 55), CGPoint(x: 164, y: 69)], fingerFill)
                Self.arrow(&ctx, CGPoint(x: 152, y: 62), CGPoint(x: 104, y: 62), accent)
            case .up:
                Self.dots(&ctx, [CGPoint(x: 93, y: 23), CGPoint(x: 107, y: 23)], fingerFill)
                Self.arrow(&ctx, CGPoint(x: 100, y: 34), CGPoint(x: 100, y: 74), accent)
            case .down:
                Self.dots(&ctx, [CGPoint(x: 93, y: 101), CGPoint(x: 107, y: 101)], fingerFill)
                Self.arrow(&ctx, CGPoint(x: 100, y: 90), CGPoint(x: 100, y: 50), accent)
            }
        case .corners(let marked):
            for c in Corner.allCases {
                let r = Self.cornerRect(c)
                let on = marked.contains(c)
                ctx.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(on ? accent.opacity(0.75) : Color.secondary.opacity(0.12)))
                if !on {
                    ctx.stroke(Path(roundedRect: r, cornerRadius: 6), with: .color(Color.secondary.opacity(0.35)), lineWidth: 1)
                }
            }
        case .force(let corner):
            if let c = corner {
                let r = Self.cornerRect(c)
                ctx.stroke(Path(roundedRect: r, cornerRadius: 6), with: .color(Color.secondary.opacity(0.35)), lineWidth: 1)
                Self.pressure(&ctx, CGPoint(x: r.midX, y: r.midY), accent, scale: 0.7)
            } else {
                Self.pressure(&ctx, CGPoint(x: 100, y: 62), accent, scale: 1)
            }
        }
    }

    private static func fingerPoints(_ n: Int) -> [CGPoint] {
        switch n {
        case 4: return [CGPoint(x: 82, y: 66), CGPoint(x: 94, y: 59), CGPoint(x: 106, y: 59), CGPoint(x: 118, y: 66)]
        case 3: return [CGPoint(x: 88, y: 64), CGPoint(x: 100, y: 58), CGPoint(x: 112, y: 64)]
        case 2: return [CGPoint(x: 93, y: 62), CGPoint(x: 107, y: 62)]
        default: return [CGPoint(x: 100, y: 62)]
        }
    }

    private static func cornerRect(_ c: Corner) -> CGRect {
        switch c {
        case .topLeft: return CGRect(x: 24, y: 14, width: 36, height: 27)
        case .topRight: return CGRect(x: 140, y: 14, width: 36, height: 27)
        case .bottomLeft: return CGRect(x: 24, y: 83, width: 36, height: 27)
        case .bottomRight: return CGRect(x: 140, y: 83, width: 36, height: 27)
        }
    }

    private static func dots(_ ctx: inout GraphicsContext, _ pts: [CGPoint], _ color: Color) {
        for p in pts {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6.5, y: p.y - 6.5, width: 13, height: 13)), with: .color(color))
        }
    }

    /// A finger pressing down hard: a dot with rings around it.
    private static func pressure(_ ctx: inout GraphicsContext, _ p: CGPoint, _ color: Color, scale: CGFloat) {
        dots(&ctx, [p], color)
        for (i, r) in [CGFloat(14), 22].enumerated() {
            let rr = r * scale
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(color.opacity(i == 0 ? 0.7 : 0.4)), lineWidth: 2.5)
        }
    }

    static func arrow(_ ctx: inout GraphicsContext, _ from: CGPoint, _ to: CGPoint, _ color: Color, width: CGFloat = 3.5, head: CGFloat = 9) {
        var line = Path()
        line.move(to: from)
        line.addLine(to: to)
        ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        let a = atan2(to.y - from.y, to.x - from.x)
        var tip = Path()
        tip.move(to: to)
        tip.addLine(to: CGPoint(x: to.x - head * cos(a - 0.5), y: to.y - head * sin(a - 0.5)))
        tip.addLine(to: CGPoint(x: to.x - head * cos(a + 0.5), y: to.y - head * sin(a + 0.5)))
        tip.closeSubpath()
        ctx.fill(tip, with: .color(color))
    }
}

// MARK: - Action pictures
//
// A small Mac screen showing what an action does. Blue is what changes,
// grey is the rest, dashed means "gone" or "where it goes", arrows show
// movement.

struct ActionArt: View {
    let kind: ActionKind

    var body: some View {
        Canvas { ctx, size in
            // Designed on a 120 × 84 grid, scaled to fit.
            let k = min(size.width / 120, size.height / 84)
            ctx.translateBy(x: (size.width - 120 * k) / 2, y: (size.height - 84 * k) / 2)
            ctx.scaleBy(x: k, y: k)
            let screen = Path(roundedRect: CGRect(x: 4, y: 4, width: 112, height: 72), cornerRadius: 7)
            ctx.fill(screen, with: .color(Color.primary.opacity(0.03)))
            ctx.stroke(screen, with: .color(Color.secondary.opacity(0.55)), lineWidth: 2)
            var bar = Path()
            bar.move(to: CGPoint(x: 4, y: 13))
            bar.addLine(to: CGPoint(x: 116, y: 13))
            ctx.stroke(bar, with: .color(Color.secondary.opacity(0.4)), lineWidth: 1)
            for el in Self.elements(kind) { Self.draw(el, in: &ctx) }
        }
        .aspectRatio(120 / 84, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(kind.title)
    }

    enum El {
        case window(CGRect, Bool)
        case ghost(CGRect)
        case arrow(CGPoint, CGPoint)
        case dock(Int?)
        case glyph(String, CGPoint, CGFloat, Bool)
        case badge(String)
        case bar(CGRect)
        case apps(CGRect, Int, Int?)
        case textDoc(CGRect)
        case tabs(Int?)
        case selection(CGRect)
        case screenBorder
    }

    // The desktop below the menu bar.
    private static let area = CGRect(x: 8, y: 17, width: 104, height: 55)
    private static let mid = CGPoint(x: 60, y: 44)

    private static func part(_ fx: CGFloat, _ fy: CGFloat, _ fw: CGFloat, _ fh: CGFloat) -> CGRect {
        CGRect(x: area.minX + area.width * fx, y: area.minY + area.height * fy,
               width: area.width * fw, height: area.height * fh).insetBy(dx: 1, dy: 1)
    }

    private static func snap(_ r: CGRect) -> [El] { [.ghost(area), .window(r, true)] }

    private static func doc(_ badge: String) -> [El] { [.textDoc(CGRect(x: 16, y: 20, width: 88, height: 50)), .badge(badge)] }

    private static func big(_ symbol: String) -> [El] { [.glyph(symbol, mid, 28, true)] }

    static func elements(_ kind: ActionKind) -> [El] {
        switch kind {
        case .macDefault: return [.glyph("macwindow", mid, 26, false)]
        case .doNothing: return [.glyph("nosign", mid, 26, false)]
        // Windows
        case .hideAllApps:
            return [.ghost(CGRect(x: 14, y: 22, width: 44, height: 30)), .ghost(CGRect(x: 58, y: 32, width: 48, height: 32)),
                    .glyph("eye.slash", mid, 22, true)]
        case .restoreHiddenApps:
            return [.window(CGRect(x: 14, y: 22, width: 44, height: 30), true), .window(CGRect(x: 58, y: 32, width: 48, height: 32), true),
                    .badge("eye")]
        case .windowSwitcher:
            return [.bar(CGRect(x: 20, y: 32, width: 80, height: 24)), .apps(CGRect(x: 28, y: 36, width: 64, height: 16), 3, 1)]
        case .minimizeWindow:
            return [.window(CGRect(x: 30, y: 19, width: 60, height: 32), true), .arrow(CGPoint(x: 60, y: 53), CGPoint(x: 60, y: 63)), .dock(2)]
        case .restoreMinimizedWindow:
            return [.dock(2), .arrow(CGPoint(x: 60, y: 63), CGPoint(x: 60, y: 53)), .window(CGRect(x: 30, y: 19, width: 60, height: 32), true)]
        case .minimizeAllWindows:
            return [.window(CGRect(x: 14, y: 19, width: 40, height: 26), true), .window(CGRect(x: 64, y: 21, width: 42, height: 26), true),
                    .arrow(CGPoint(x: 36, y: 47), CGPoint(x: 52, y: 63)), .arrow(CGPoint(x: 84, y: 49), CGPoint(x: 68, y: 63)), .dock(nil)]
        case .restoreAllMinimized:
            return [.dock(nil), .arrow(CGPoint(x: 52, y: 63), CGPoint(x: 36, y: 48)), .arrow(CGPoint(x: 68, y: 63), CGPoint(x: 84, y: 50)),
                    .window(CGRect(x: 14, y: 19, width: 40, height: 26), true), .window(CGRect(x: 64, y: 21, width: 42, height: 26), true)]
        // Snapping
        case .snapLeft: return snap(part(0, 0, 0.5, 1))
        case .snapRight: return snap(part(0.5, 0, 0.5, 1))
        case .snapTop: return snap(part(0, 0, 1, 0.5))
        case .snapBottom: return snap(part(0, 0.5, 1, 0.5))
        case .snapTopLeft: return snap(part(0, 0, 0.5, 0.5))
        case .snapTopRight: return snap(part(0.5, 0, 0.5, 0.5))
        case .snapBottomLeft: return snap(part(0, 0.5, 0.5, 0.5))
        case .snapBottomRight: return snap(part(0.5, 0.5, 0.5, 0.5))
        case .snapLeftThird: return snap(part(0, 0, 1.0 / 3, 1))
        case .snapCenterThird: return snap(part(1.0 / 3, 0, 1.0 / 3, 1))
        case .snapRightThird: return snap(part(2.0 / 3, 0, 1.0 / 3, 1))
        case .snapLeftTwoThirds: return snap(part(0, 0, 2.0 / 3, 1))
        case .snapRightTwoThirds: return snap(part(1.0 / 3, 0, 2.0 / 3, 1))
        case .maximizeWindow:
            return [.window(area, true), .arrow(CGPoint(x: 48, y: 38), CGPoint(x: 22, y: 24)), .arrow(CGPoint(x: 72, y: 50), CGPoint(x: 98, y: 64))]
        case .toggleMaximizeWindow:
            return [.window(area, true), .ghost(part(0.25, 0.22, 0.5, 0.56)), .badge("arrow.up.left.and.arrow.down.right")]
        case .maximizeAllWindows:
            return [.window(CGRect(x: 13, y: 20, width: 98, height: 51), true), .window(CGRect(x: 9, y: 18, width: 98, height: 51), true)]
        case .centerWindow:
            return [.window(part(0.25, 0.18, 0.5, 0.64), true), .arrow(CGPoint(x: 12, y: 44), CGPoint(x: 30, y: 44)),
                    .arrow(CGPoint(x: 108, y: 44), CGPoint(x: 90, y: 44))]
        case .restoreWindowSize:
            return [.ghost(area), .window(part(0.18, 0.18, 0.46, 0.52), true), .arrow(CGPoint(x: 104, y: 66), CGPoint(x: 72, y: 50))]
        case .moveToNextDisplay:
            return [.window(CGRect(x: 12, y: 26, width: 40, height: 30), true), .ghost(CGRect(x: 68, y: 26, width: 40, height: 30)),
                    .arrow(CGPoint(x: 54, y: 41), CGPoint(x: 66, y: 41)), .badge("display.2")]
        // Tabs
        case .nextTab: return [.tabs(2), .arrow(CGPoint(x: 72, y: 50), CGPoint(x: 96, y: 50))]
        case .previousTab: return [.tabs(0), .arrow(CGPoint(x: 48, y: 50), CGPoint(x: 24, y: 50))]
        case .newTab: return [.tabs(nil), .glyph("plus", CGPoint(x: 60, y: 50), 20, true)]
        case .closeTab: return [.tabs(1), .glyph("xmark", CGPoint(x: 60, y: 50), 18, true)]
        case .reopenTab: return [.tabs(1), .glyph("arrow.counterclockwise", CGPoint(x: 60, y: 50), 20, true)]
        // Shortcuts and apps
        case .keyboardShortcut: return big("command")
        case .openApp:
            return [.dock(2), .arrow(CGPoint(x: 60, y: 63), CGPoint(x: 60, y: 46)), .window(CGRect(x: 36, y: 19, width: 48, height: 24), true)]
        case .forceQuit: return big("xmark.octagon")
        case .middleClick: return big("computermouse")
        // Editing
        case .copy: return doc("doc.on.doc")
        case .paste: return doc("doc.on.clipboard")
        case .cut: return doc("scissors")
        case .undo: return doc("arrow.uturn.backward")
        case .redo: return doc("arrow.uturn.forward")
        case .pasteWithoutFormatting: return doc("doc.plaintext")
        case .selectAll: return [.textDoc(CGRect(x: 16, y: 20, width: 88, height: 50)), .selection(CGRect(x: 20, y: 30, width: 80, height: 34))]
        case .find: return doc("magnifyingglass")
        case .findNext: return doc("chevron.down")
        case .save: return doc("square.and.arrow.down")
        case .newDocument: return doc("doc.badge.plus")
        case .deleteWord: return doc("delete.left")
        case .lineStart: return doc("arrow.left.to.line")
        case .lineEnd: return doc("arrow.right.to.line")
        case .documentStart: return doc("arrow.up.to.line")
        case .documentEnd: return doc("arrow.down.to.line")
        case .emojiPicker: return big("face.smiling")
        // Media
        case .playPause: return big("playpause.fill")
        case .nextTrack: return big("forward.end.fill")
        case .previousTrack: return big("backward.end.fill")
        case .volumeUp: return big("speaker.plus.fill")
        case .volumeDown: return big("speaker.minus.fill")
        case .mute: return big("speaker.slash.fill")
        case .volumeSlider:
            return [.glyph("speaker.wave.2.fill", CGPoint(x: 50, y: 44), 24, true), .arrow(CGPoint(x: 92, y: 62), CGPoint(x: 92, y: 24))]
        // Screenshots
        case .screenshotArea:
            return [.window(CGRect(x: 14, y: 20, width: 92, height: 48), false), .selection(CGRect(x: 32, y: 28, width: 50, height: 30))]
        case .screenshotAreaToClipboard:
            return [.window(CGRect(x: 14, y: 20, width: 92, height: 48), false), .selection(CGRect(x: 26, y: 28, width: 46, height: 30)),
                    .badge("doc.on.clipboard")]
        case .screenshotScreen:
            return [.window(CGRect(x: 14, y: 20, width: 48, height: 30), false), .window(CGRect(x: 56, y: 32, width: 50, height: 32), false),
                    .screenBorder, .badge("camera")]
        case .screenshotScreenToClipboard:
            return [.window(CGRect(x: 14, y: 20, width: 48, height: 30), false), .window(CGRect(x: 56, y: 32, width: 50, height: 32), false),
                    .screenBorder, .badge("doc.on.clipboard")]
        case .screenshotWindow:
            return [.window(CGRect(x: 12, y: 19, width: 40, height: 28), false), .window(CGRect(x: 38, y: 26, width: 56, height: 36), true),
                    .badge("camera")]
        case .screenshotToolbar:
            return [.ghost(CGRect(x: 26, y: 22, width: 68, height: 30)), .bar(CGRect(x: 28, y: 58, width: 64, height: 12)),
                    .apps(CGRect(x: 32, y: 60, width: 56, height: 8), 5, 0)]
        // Mission Control and Spaces
        case .missionControl:
            let w: CGFloat = 30, h: CGFloat = 22
            return [(10, 19), (45, 19), (80, 19), (10, 47), (45, 47), (80, 47)].enumerated().map { i, p in
                .window(CGRect(x: CGFloat(p.0), y: CGFloat(p.1), width: w, height: h), i == 4)
            }
        case .appExpose:
            return [.window(CGRect(x: 12, y: 19, width: 30, height: 22), true), .window(CGRect(x: 45, y: 19, width: 30, height: 22), true),
                    .window(CGRect(x: 78, y: 19, width: 30, height: 22), false), .dock(2)]
        case .showDesktop:
            return [.window(CGRect(x: 8, y: 22, width: 22, height: 32), false), .window(CGRect(x: 90, y: 26, width: 22, height: 32), false),
                    .arrow(CGPoint(x: 50, y: 40), CGPoint(x: 34, y: 40)), .arrow(CGPoint(x: 70, y: 40), CGPoint(x: 86, y: 40)),
                    .glyph("folder.fill", CGPoint(x: 60, y: 58), 12, true)]
        case .launchpad:
            return [.apps(CGRect(x: 18, y: 22, width: 84, height: 16), 5, nil), .apps(CGRect(x: 18, y: 46, width: 84, height: 16), 5, 2)]
        case .previousSpace:
            return [.window(CGRect(x: 10, y: 20, width: 46, height: 48), true), .ghost(CGRect(x: 64, y: 20, width: 46, height: 48)),
                    .arrow(CGPoint(x: 70, y: 44), CGPoint(x: 52, y: 44))]
        case .nextSpace:
            return [.ghost(CGRect(x: 10, y: 20, width: 46, height: 48)), .window(CGRect(x: 64, y: 20, width: 46, height: 48), true),
                    .arrow(CGPoint(x: 50, y: 44), CGPoint(x: 68, y: 44))]
        case .spotlight:
            return [.bar(CGRect(x: 22, y: 30, width: 76, height: 16)), .glyph("magnifyingglass", CGPoint(x: 32, y: 38), 11, true)]
        case .lockScreen: return big("lock.fill")
        }
    }

    private static func draw(_ el: El, in ctx: inout GraphicsContext) {
        let accent = Color.accentColor
        let grey = Color.secondary
        switch el {
        case .window(let r, let on):
            let p = Path(roundedRect: r, cornerRadius: 3)
            ctx.fill(p, with: .color(on ? accent.opacity(0.28) : grey.opacity(0.15)))
            ctx.stroke(p, with: .color(on ? accent : grey.opacity(0.6)), lineWidth: on ? 2 : 1.2)
            ctx.fill(Path(ellipseIn: CGRect(x: r.minX + 3.4, y: r.minY + 3.4, width: 3.2, height: 3.2)),
                     with: .color(on ? accent : grey.opacity(0.6)))
        case .ghost(let r):
            ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(grey.opacity(0.6)),
                       style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        case .arrow(let a, let b):
            GestureArt.arrow(&ctx, a, b, accent, width: 2.5, head: 6.5)
        case .dock(let slot):
            let d = CGRect(x: 36, y: 65, width: 48, height: 8)
            ctx.fill(Path(roundedRect: d, cornerRadius: 3), with: .color(grey.opacity(0.15)))
            ctx.stroke(Path(roundedRect: d, cornerRadius: 3), with: .color(grey.opacity(0.6)), lineWidth: 1)
            for i in 0..<5 {
                let r = CGRect(x: 39 + CGFloat(i) * 9, y: 66.5, width: 6.5, height: 5)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1.2), with: .color(i == slot ? accent : grey.opacity(0.35)))
            }
        case .glyph(let name, let at, let size, let on):
            ctx.draw(Text(Image(systemName: name)).font(.system(size: size, weight: .semibold))
                        .foregroundColor(on ? accent : grey), at: at)
        case .badge(let name):
            let c = CGPoint(x: 100, y: 61)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 11, y: c.y - 11, width: 22, height: 22)), with: .color(accent))
            ctx.draw(Text(Image(systemName: name)).font(.system(size: 11, weight: .bold)).foregroundColor(.white), at: c)
        case .bar(let r):
            let p = Path(roundedRect: r, cornerRadius: min(6, r.height / 2))
            ctx.fill(p, with: .color(Color.primary.opacity(0.06)))
            ctx.stroke(p, with: .color(grey.opacity(0.6)), lineWidth: 1)
        case .apps(let r, let n, let hi):
            let side = r.height
            let gap = n > 1 ? (r.width - side * CGFloat(n)) / CGFloat(n - 1) : 0
            for i in 0..<n {
                let sq = CGRect(x: r.minX + CGFloat(i) * (side + gap), y: r.minY, width: side, height: side)
                let p = Path(roundedRect: sq, cornerRadius: side * 0.25)
                ctx.fill(p, with: .color(i == hi ? accent.opacity(0.35) : grey.opacity(0.18)))
                ctx.stroke(p, with: .color(i == hi ? accent : grey.opacity(0.5)), lineWidth: i == hi ? 2 : 1)
            }
        case .textDoc(let r):
            draw(.window(r, false), in: &ctx)
            for (i, f) in [CGFloat(0.72), 0.86, 0.6, 0.78].enumerated() {
                let y = r.minY + 14 + CGFloat(i) * 9
                guard y < r.maxY - 4 else { break }
                var line = Path()
                line.move(to: CGPoint(x: r.minX + 7, y: y))
                line.addLine(to: CGPoint(x: r.minX + 7 + (r.width - 14) * f, y: y))
                ctx.stroke(line, with: .color(grey.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        case .tabs(let hi):
            draw(.window(CGRect(x: 10, y: 26, width: 100, height: 46), false), in: &ctx)
            for i in 0..<3 {
                let r = CGRect(x: 12 + CGFloat(i) * 31, y: 18, width: 28, height: 9)
                let p = Path(roundedRect: r, cornerRadius: 2.5)
                ctx.fill(p, with: .color(i == hi ? accent.opacity(0.35) : grey.opacity(0.15)))
                ctx.stroke(p, with: .color(i == hi ? accent : grey.opacity(0.6)), lineWidth: i == hi ? 2 : 1)
            }
        case .selection(let r):
            ctx.fill(Path(r), with: .color(accent.opacity(0.14)))
            ctx.stroke(Path(r), with: .color(accent), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
        case .screenBorder:
            ctx.stroke(Path(roundedRect: CGRect(x: 6, y: 6, width: 108, height: 68), cornerRadius: 6), with: .color(accent),
                       style: StrokeStyle(lineWidth: 2.5, dash: [5, 4]))
        }
    }
}
