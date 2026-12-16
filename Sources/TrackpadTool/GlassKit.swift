// GlassKit.swift: Liquid Glass helpers.
// Needs SDK 26 or later to show glass (build.sh records the SDK version).
// Runs on macOS 13+, with calm materials before macOS 26.
import AppKit
import SwiftUI

enum GlassLook { case regular, clear }

enum GlassMotion {
    /// Opening and morphing: a little overshoot.
    static let open = Animation.spring(response: 0.38, dampingFraction: 0.72)
    static let close = Animation.spring(response: 0.30, dampingFraction: 0.90)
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
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            // The system handles Reduce Transparency and Increase Contrast here.
            content
                .glassEffect(glass, in: shape)
                .background(shape.fill(Color.black.opacity(look == .clear ? 0.35 : 0)))
        } else {
            content
                .background(shape.fill((tint ?? .clear).opacity(0.25)))
                .background(shape.fill(fallbackFill))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        }
    }

    private var fallbackFill: AnyShapeStyle {
        reduceTransparency ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                           : AnyShapeStyle(.regularMaterial)
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        let base: Glass = look == .clear ? .clear : .regular
        return base.tint(tint).interactive(interactive)
    }
}

extension View {
    /// Apply last, after padding, font and frame.
    func glassSurface<S: InsettableShape>(_ look: GlassLook = .regular, tint: Color? = nil,
                                          interactive: Bool = false, in shape: S) -> some View {
        modifier(GlassSurface(look: look, tint: tint, interactive: interactive, shape: shape))
    }

    /// Gives a glass shape an identity, so it can melt into others in the same GlassGroup.
    @ViewBuilder
    func glassMorph<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(macOS 26.0, *) {
            glassEffectID(id, in: namespace)
        } else {
            transition(.scale(scale: 0.9).combined(with: .opacity))
        }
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
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
