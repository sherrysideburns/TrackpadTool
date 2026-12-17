// GlassKit.swift: Liquid Glass helpers.
// Needs SDK 26 or later to show glass (build.sh records the SDK version).
// Runs on macOS 13+, with calm materials before macOS 26. Older toolchains
// (Swift before 6.2, no macOS 26 SDK) build the material fallback only.
import AppKit
import SwiftUI

enum GlassLook {
    case regular, clear
    /// Floating panels and HUDs: Control Center's look (see GlassSurface).
    case panel
}

enum GlassMotion {
    /// Opening and morphing: a little overshoot.
    static let open = Animation.spring(response: 0.38, dampingFraction: 0.72)
    static let close = Animation.spring(response: 0.30, dampingFraction: 0.90)
    /// Glass appearing out of thin air: a little slower, so the light can bend in.
    static let appear = Animation.spring(response: 0.45, dampingFraction: 0.80)
}

/// Glass shows on macOS 26 and later; earlier versions use materials.
var glassAvailable: Bool {
    if #available(macOS 26.0, *) { return true }
    return false
}

private struct GlassSurface<S: InsettableShape>: ViewModifier {
    let look: GlassLook
    let tint: Color?
    let interactive: Bool
    let dimming: Double
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            // The system handles Reduce Transparency and Increase Contrast here.
            panelScheme(
                inside(content)
                    .glassEffect(glass, in: shape)
                    .background(shape.fill(Color.black.opacity(look == .clear ? dimming : 0)))
                    // Panel glass a little lighter than plain dark glass
                    // (about 15%), closer to Control Center.
                    .background(shape.fill(Color.white.opacity(look == .panel ? 0.15 : 0)))
            )
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    /// `.panel` is Control Center's glass: dark glass, which keeps the colours
    /// behind it (darkened and frosted; a grey tint over light glass made them
    /// dull), with white content, in light and dark mode alike.
    @ViewBuilder
    private func panelScheme<V: View>(_ view: V) -> some View {
        if look == .panel { view.environment(\.colorScheme, .dark) } else { view }
    }

    @ViewBuilder
    private func inside(_ content: Content) -> some View {
        if look == .panel { content.environment(\.colorScheme, .dark) } else { content }
    }

    private func fallback(_ content: Content) -> some View {
        inside(content)
            .background(shape.fill(Color.black.opacity(look == .panel ? 0.3 : 0)))
            .background(shape.fill((tint ?? .clear).opacity(0.25)))
            .background(shape.fill(fallbackFill))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }

    private var fallbackFill: AnyShapeStyle {
        reduceTransparency ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                           : AnyShapeStyle(.regularMaterial)
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var glass: Glass {
        let base: Glass = look == .clear ? .clear : .regular   // .panel is regular glass
        return base.tint(tint).interactive(interactive)
    }
    #endif
}

extension View {
    /// Apply last, after padding, font and frame. `dimming` (black beneath
    /// the glass) is only used by `.clear`: more = more readable, less = more
    /// see-through.
    func glassSurface<S: InsettableShape>(_ look: GlassLook = .regular, tint: Color? = nil,
                                          interactive: Bool = false, dimming: Double = 0.35,
                                          in shape: S) -> some View {
        modifier(GlassSurface(look: look, tint: tint, interactive: interactive,
                              dimming: dimming, shape: shape))
    }

    /// How glass enters and leaves: `materialize` lets light bend in out of
    /// thin air; otherwise it melts into a partner with the same glass ID.
    @ViewBuilder
    func glassEntrance(materialize: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffectTransition(materialize ? .materialize : .matchedGeometry)
        } else {
            transition(.opacity)
        }
        #else
        transition(.opacity)
        #endif
    }

    /// Gives a glass shape an identity, so it can melt into others in the same GlassGroup.
    @ViewBuilder
    func glassMorph<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffectID(id, in: namespace)
        } else {
            transition(.scale(scale: 0.9).combined(with: .opacity))
        }
        #else
        transition(.scale(scale: 0.9).combined(with: .opacity))
        #endif
    }
}

/// Neighbouring glass belongs in one group: one rendering pass, and shapes can merge.
struct GlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    @ViewBuilder
    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Sets up a floating panel for glass: transparent and no window shadow
/// (the glass draws its own). It follows the Mac's light or dark look, like
/// Control Center: light glass shows the colours behind it bending at its
/// edges and the light on its rims best.
func prepareGlassPanel(_ p: NSPanel) {
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = false
    // Control Center's glass is dark glass in light and dark mode alike.
    p.appearance = NSAppearance(named: .darkAqua)
}

/// Room around glass for its shadow and flex.
let glassMargin: CGFloat = 24
