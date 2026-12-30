import AppKit
import SwiftUI

// MARK: - Practice picture

/// The practice picture: three fingers sliding left over and over, about
/// every two seconds. With Reduce Motion on it is the still picture, arrows
/// and all. The timeline runs only while the picture is on screen.
struct PracticeSwipeArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Length of one slide in seconds.
    static let period: TimeInterval = 2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            GestureArt(fingers: 3, mark: .swipe([.left]), label: "Three fingers swiping left")
                .gliding(reduceMotion ? nil : Self.position(at: context.date))
        }
    }

    /// Where the slide is at a moment: 0 at the start, up to 1 at the end, then again.
    static func position(at date: Date) -> Double {
        let remainder = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        // The remainder is negative for dates before the reference date: wrap it into 0..<period.
        let seconds = remainder < 0 ? remainder + period : remainder
        return seconds / period
    }
}

// MARK: - Gesture pictures
//
// A small trackpad with the fingers on it and what they do: arrows for a
// swipe, a dashed ring for a click, the corners for corner clicks. Drawn,
// not image files, so they stay sharp and follow light and dark mode.

/// Equatable: SwiftUI redraws a picture only when what it shows changes.
struct GestureArt: View, Equatable {
    enum Dir: Equatable { case up, down, left, right }

    enum Mark: Equatable {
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
    /// A muted picture in this colour instead of grey (white on glass).
    var mutedColor: Color?
    /// Practice only: how far the fingers of a left swipe have slid, 0 to 1.
    /// Nil draws the still picture.
    var glide: Double?

    /// Pure white when muted: for pictures on glass, where grey is too faint.
    func whiteWhenMuted() -> GestureArt {
        var copy = self
        copy.mutedColor = .white
        return copy
    }

    /// The same picture with the fingers at a point of their slide.
    func gliding(_ position: Double?) -> GestureArt {
        var copy = self
        copy.glide = position
        return copy
    }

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
        case .tipTap, .edgeSwipes, .forcePress: self.init(row.gestures[0], muted: muted)
        }
    }

    var body: some View {
        let accent = muted ? (mutedColor ?? Color.secondary) : Color.accentColor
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

    // Style "fingertips" (B4): the fingers as upright fingertip capsules,
    // seen from above, with no trackpad around them; small chevrons for the
    // directions of a swipe; ripples under the fingers for a click or a
    // press; a soft frame only where the trackpad's edges or corners matter.
    // Drawn bold so it still reads at 20 pt.

    private func paint(_ ctx: inout GraphicsContext, accent: Color) {
        let faint = accent.opacity(0.35)
        switch mark {
        case .swipe(let dirs):
            let t = Self.tips(fingers)
            if let g = glide, dirs == [.left] {
                // The practice picture: the fingers slide left and fade; the arrows stay.
                let moved = Tips(centers: t.centers.map { CGPoint(x: $0.x - 60 * g, y: $0.y) }, w: t.w, h: t.h)
                Self.drawTips(&ctx, moved, accent.opacity(1 - 0.7 * g))
            } else {
                Self.drawTips(&ctx, t, accent)
            }
            let single = dirs.count == 1
            for d in dirs {
                let p = Self.chevronPoint(d, t)
                Self.chevron(&ctx, p, d, accent)
                if single {
                    // One direction: a second chevron behind it, so it points harder.
                    Self.chevron(&ctx, Self.step(p, d, by: -16), d, accent.opacity(0.45))
                }
            }
        case .click:
            let t = Self.tips(fingers, cy: 54)
            Self.drawTips(&ctx, t, accent)
            Self.ripples(&ctx, from: t.left, to: t.right, accent)
        case .tipTap(let side):
            // One finger rests (faint), the other taps beside it with a ripple.
            let rest = CGPoint(x: side == .left ? 116 : 84, y: 54)
            let tap = CGPoint(x: side == .left ? 76 : 124, y: 54)
            Self.tip(&ctx, rest, w: 18, h: 44, faint)
            Self.tip(&ctx, tap, w: 18, h: 44, accent)
            Self.ripples(&ctx, from: tap.x - 2, to: tap.x + 2, accent)
        case .edge(let side):
            Self.frame(&ctx, faint)
            Self.edgeBar(&ctx, side, accent)
            switch side {
            case .left:
                Self.tip(&ctx, CGPoint(x: 44, y: 46), w: 16, h: 36, accent)
                Self.tip(&ctx, CGPoint(x: 44, y: 82), w: 16, h: 36, accent)
                Self.chevron(&ctx, CGPoint(x: 84, y: 62), .right, accent)
                Self.chevron(&ctx, CGPoint(x: 104, y: 62), .right, accent.opacity(0.45))
            case .right:
                Self.tip(&ctx, CGPoint(x: 156, y: 46), w: 16, h: 36, accent)
                Self.tip(&ctx, CGPoint(x: 156, y: 82), w: 16, h: 36, accent)
                Self.chevron(&ctx, CGPoint(x: 116, y: 62), .left, accent)
                Self.chevron(&ctx, CGPoint(x: 96, y: 62), .left, accent.opacity(0.45))
            case .up:
                Self.tip(&ctx, CGPoint(x: 86, y: 34), w: 16, h: 34, accent)
                Self.tip(&ctx, CGPoint(x: 114, y: 34), w: 16, h: 34, accent)
                Self.chevron(&ctx, CGPoint(x: 100, y: 76), .down, accent)
                Self.chevron(&ctx, CGPoint(x: 100, y: 94), .down, accent.opacity(0.45))
            case .down:
                Self.tip(&ctx, CGPoint(x: 86, y: 90), w: 16, h: 34, accent)
                Self.tip(&ctx, CGPoint(x: 114, y: 90), w: 16, h: 34, accent)
                Self.chevron(&ctx, CGPoint(x: 100, y: 48), .up, accent)
                Self.chevron(&ctx, CGPoint(x: 100, y: 30), .up, accent.opacity(0.45))
            }
        case .corners(let marked):
            Self.frame(&ctx, faint)
            for c in Corner.allCases {
                Self.tip(&ctx, Self.cornerPoint(c), w: 18, h: 34,
                         marked.contains(c) ? accent : accent.opacity(0.18))
            }
        case .force(let corner):
            if let c = corner {
                Self.frame(&ctx, faint)
                let p = Self.cornerPoint(c)
                let tipP = CGPoint(x: p.x, y: p.y - (c == .bottomLeft || c == .bottomRight ? 10 : 0))
                Self.tip(&ctx, tipP, w: 18, h: 30, accent)
                // A short ripple under the corner finger, pointing into the pad.
                let below = c == .bottomLeft || c == .bottomRight ? tipP.y + 22 : tipP.y + 24
                var r = Path()
                r.move(to: CGPoint(x: tipP.x - 16, y: below))
                r.addQuadCurve(to: CGPoint(x: tipP.x + 16, y: below), control: CGPoint(x: tipP.x, y: below + 10))
                ctx.stroke(r, with: .color(accent), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            } else {
                // One finger pressing hard: three ripples.
                Self.tip(&ctx, CGPoint(x: 100, y: 44), w: 24, h: 52, accent)
                for (k, o) in [CGFloat(1), 0.6, 0.3].enumerated() {
                    let y = 84 + CGFloat(k) * 14
                    let half = 24 + CGFloat(k) * 16
                    var r = Path()
                    r.move(to: CGPoint(x: 100 - half, y: y))
                    r.addQuadCurve(to: CGPoint(x: 100 + half, y: y), control: CGPoint(x: 100, y: y + 14))
                    ctx.stroke(r, with: .color(accent.opacity(o)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                }
            }
        }
    }

    /// Where the fingertips sit: centres, plus the outer x positions.
    private struct Tips {
        var centers: [CGPoint]
        var w: CGFloat
        var h: CGFloat
        var left: CGFloat { centers.first?.x ?? 100 }
        var right: CGFloat { centers.last?.x ?? 100 }
    }

    /// The fingers in a slight arc, like a hand: outer fingers a little lower.
    private static func tips(_ n: Int, cy: CGFloat = 62) -> Tips {
        let n = max(1, n)
        let w: CGFloat = n >= 4 ? 13 : (n == 3 ? 16 : (n == 2 ? 18 : 22))
        let gap: CGFloat = n >= 4 ? 26 : (n == 3 ? 30 : 32)
        let arc: CGFloat = n >= 3 ? 12 : 0
        let x0 = 100 - gap * CGFloat(n - 1) / 2
        let centers = (0..<n).map { i -> CGPoint in
            let outer = i == 0 || i == n - 1
            return CGPoint(x: x0 + CGFloat(i) * gap, y: cy + (outer ? arc / 2 : -arc / 2))
        }
        return Tips(centers: centers, w: w, h: 44)
    }

    private static func drawTips(_ ctx: inout GraphicsContext, _ t: Tips, _ color: Color) {
        for c in t.centers { tip(&ctx, c, w: t.w, h: t.h, color) }
    }

    private static func tip(_ ctx: inout GraphicsContext, _ c: CGPoint, w: CGFloat, h: CGFloat, _ color: Color) {
        ctx.fill(Path(roundedRect: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h), cornerRadius: w / 2),
                 with: .color(color))
    }

    private static func chevronPoint(_ d: Dir, _ t: Tips) -> CGPoint {
        switch d {
        case .up: return CGPoint(x: 100, y: 8)
        case .down: return CGPoint(x: 100, y: 116)
        case .left: return CGPoint(x: t.left - 32, y: 62)
        case .right: return CGPoint(x: t.right + 32, y: 62)
        }
    }

    private static func step(_ p: CGPoint, _ d: Dir, by k: CGFloat) -> CGPoint {
        switch d {
        case .up: return CGPoint(x: p.x, y: p.y - k)
        case .down: return CGPoint(x: p.x, y: p.y + k)
        case .left: return CGPoint(x: p.x - k, y: p.y)
        case .right: return CGPoint(x: p.x + k, y: p.y)
        }
    }

    /// A small chevron whose point is at `p`, pointing in direction `d`.
    private static func chevron(_ ctx: inout GraphicsContext, _ p: CGPoint, _ d: Dir, _ color: Color,
                                size s: CGFloat = 12) {
        let (a, b): (CGPoint, CGPoint)
        switch d {
        case .up: (a, b) = (CGPoint(x: p.x - s, y: p.y + s), CGPoint(x: p.x + s, y: p.y + s))
        case .down: (a, b) = (CGPoint(x: p.x - s, y: p.y - s), CGPoint(x: p.x + s, y: p.y - s))
        case .left: (a, b) = (CGPoint(x: p.x + s, y: p.y - s), CGPoint(x: p.x + s, y: p.y + s))
        case .right: (a, b) = (CGPoint(x: p.x - s, y: p.y - s), CGPoint(x: p.x - s, y: p.y + s))
        }
        var path = Path()
        path.move(to: a)
        path.addLine(to: p)
        path.addLine(to: b)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
    }

    /// Two ripples under the fingers: pressing down.
    private static func ripples(_ ctx: inout GraphicsContext, from left: CGFloat, to right: CGFloat, _ color: Color) {
        var r1 = Path()
        r1.move(to: CGPoint(x: left - 16, y: 92))
        r1.addQuadCurve(to: CGPoint(x: right + 16, y: 92), control: CGPoint(x: (left + right) / 2, y: 108))
        ctx.stroke(r1, with: .color(color), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        var r2 = Path()
        r2.move(to: CGPoint(x: left - 30, y: 108))
        r2.addQuadCurve(to: CGPoint(x: right + 30, y: 108), control: CGPoint(x: (left + right) / 2, y: 128))
        ctx.stroke(r2, with: .color(color.opacity(0.5)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
    }

    /// A soft outline of the trackpad, only where its edges matter.
    private static func frame(_ ctx: inout GraphicsContext, _ color: Color) {
        ctx.stroke(Path(roundedRect: CGRect(x: 14, y: 4, width: 172, height: 116), cornerRadius: 24),
                   with: .color(color), lineWidth: 7)
    }

    private static func edgeBar(_ ctx: inout GraphicsContext, _ side: Dir, _ color: Color) {
        var p = Path()
        switch side {
        case .left: p.move(to: CGPoint(x: 14, y: 30)); p.addLine(to: CGPoint(x: 14, y: 94))
        case .right: p.move(to: CGPoint(x: 186, y: 30)); p.addLine(to: CGPoint(x: 186, y: 94))
        case .up: p.move(to: CGPoint(x: 50, y: 4)); p.addLine(to: CGPoint(x: 150, y: 4))
        case .down: p.move(to: CGPoint(x: 50, y: 120)); p.addLine(to: CGPoint(x: 150, y: 120))
        }
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 10, lineCap: .round))
    }

    private static func cornerPoint(_ c: Corner) -> CGPoint {
        switch c {
        case .topLeft: return CGPoint(x: 38, y: 26)
        case .topRight: return CGPoint(x: 162, y: 26)
        case .bottomLeft: return CGPoint(x: 38, y: 98)
        case .bottomRight: return CGPoint(x: 162, y: 98)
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
