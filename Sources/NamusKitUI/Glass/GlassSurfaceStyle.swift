import SwiftUI

/// How a glass surface is drawn: regular or clear Liquid Glass, tinted with a tone, reacting to touch, dimmed.
///
/// Glass belongs on the layer that floats over content: bars, floating buttons, panels. Use ``regular`` for most
/// surfaces, and ``clear`` only over photos, video and other rich backgrounds; clear glass lays a dark dimming layer
/// beneath itself so what sits on it stays readable.
///
/// ```swift
/// controls.glassSurface(.regular.interactive(), in: .capsule)
/// closeButton.glassSurface(.clear, in: .circle)
/// ```
///
/// A glass surface adapts to accessibility settings: with Reduce Transparency it becomes a solid surface of the
/// theme, outlined by its separator; with Increase Contrast, clear glass becomes regular glass.
public struct GlassSurfaceStyle: Sendable, Hashable {
    /// Whether the glass is clear rather than regular.
    var isClear: Bool
    /// The tone the glass is tinted with, if any.
    var tint: Tone?
    /// Whether the glass reacts to touch and pointer.
    var isInteractive: Bool
    /// The opacity of the black layer beneath the glass.
    var dimming: Double

    /// Regular glass: blurs what's behind it so text on it reads. For most floating surfaces.
    public static let regular = GlassSurfaceStyle(isClear: false, tint: nil, isInteractive: false, dimming: 0)

    /// Clear glass, for surfaces over photos and video, with a black layer at 35% beneath it, as Apple suggests for
    /// bright content. Content on it is white.
    public static let clear = GlassSurfaceStyle(isClear: true, tint: nil, isInteractive: false, dimming: 0.35)

    /// This glass tinted with `tone`'s fill; content on it takes the tone's content colour.
    public func tinted(_ tone: Tone = .accent) -> GlassSurfaceStyle {
        var style = self
        style.tint = tone
        return style
    }

    /// This glass, reacting to touch and pointer as a control does. Use it only on views that respond to input.
    public func interactive(_ isInteractive: Bool = true) -> GlassSurfaceStyle {
        var style = self
        style.isInteractive = isInteractive
        return style
    }

    /// This glass with a black layer at `opacity` beneath it, from 0 (none) to 1. Over bright content, white text
    /// needs about 55% to reach 4.5:1 and icons about 45% to reach 3:1.
    public func dimmed(_ opacity: Double) -> GlassSurfaceStyle {
        var style = self
        style.dimming = min(max(opacity, 0), 1)
        return style
    }

    /// What a surface draws, given the accessibility settings it is drawn with.
    enum Rendering: Hashable {
        /// Liquid Glass, regular or clear, with a black layer of `dimming` beneath it.
        case glass(isClear: Bool, dimming: Double)
        /// An opaque surface, for Reduce Transparency.
        case solid
    }

    /// What this style draws with Reduce Transparency on or off, at `contrast`.
    func rendering(reduceTransparency: Bool, contrast: ColorSchemeContrast) -> Rendering {
        if reduceTransparency {
            return .solid
        }
        if isClear && contrast == .increased {
            return .glass(isClear: false, dimming: 0)
        }
        return .glass(isClear: isClear, dimming: dimming)
    }
}

extension View {
    /// Draws this view on a glass surface of `style`, in `shape`, following the theme and accessibility settings.
    ///
    /// Apply it after the view's padding and frame, as with any background. Place neighbouring glass surfaces in one
    /// `GlassEffectContainer`, so they are drawn together and can blend: glass can't sample other glass.
    ///
    /// - Parameters:
    ///   - style: Regular or clear glass, and how it's tinted, dimmed and whether it reacts to touch.
    ///   - shape: The surface's shape. A capsule by default.
    public func glassSurface(_ style: GlassSurfaceStyle = .regular, in shape: some Shape = Capsule()) -> some View {
        modifier(GlassSurfaceModifier(style: style, shape: shape))
    }
}

/// Draws glass, or a solid surface with Reduce Transparency, in one view structure: switching between them changes
/// values, not views, so the content keeps its identity and state.
private struct GlassSurfaceModifier<SurfaceShape: Shape>: ViewModifier {
    let style: GlassSurfaceStyle
    let shape: SurfaceShape

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let rendering = style.rendering(reduceTransparency: reduceTransparency, contrast: contrast)
        let palette = theme.palette
        let tone = style.tint.map { palette[$0] }
        let isSolid = rendering == .solid
        content
            .foregroundStyle(contentStyle(rendering: rendering, tone: tone, palette: palette))
            .background(isSolid ? tone?.fill ?? palette.surface : Color.clear, in: shape)
            .overlay(shape.stroke(isSolid && tone == nil ? palette.separator : Color.clear, lineWidth: 1))
            .glassEffect(glass(rendering: rendering, tone: tone), in: shape)
            .background(Color.black.opacity(dimming(rendering)), in: shape)
    }

    private func glass(rendering: GlassSurfaceStyle.Rendering, tone: ToneColors<Color>?) -> Glass {
        guard case let .glass(isClear, _) = rendering else { return .identity }
        let glass: Glass = isClear ? .clear : .regular
        return glass.tint(tone?.fill).interactive(style.isInteractive)
    }

    private func dimming(_ rendering: GlassSurfaceStyle.Rendering) -> Double {
        guard case let .glass(_, dimming) = rendering else { return 0 }
        return dimming
    }

    /// Content takes the tone's content colour on tinted glass, white on clear glass, the theme's text colour on a
    /// solid surface, and keeps its own colour on regular glass.
    private func contentStyle(
        rendering: GlassSurfaceStyle.Rendering,
        tone: ToneColors<Color>?,
        palette: Palette<Color>
    ) -> AnyShapeStyle {
        if let tone {
            return AnyShapeStyle(tone.onFill)
        }
        switch rendering {
        case .solid: return AnyShapeStyle(palette.primaryText)
        case .glass(isClear: true, _): return AnyShapeStyle(Color.white)
        case .glass(isClear: false, _): return AnyShapeStyle(.foreground)
        }
    }
}
