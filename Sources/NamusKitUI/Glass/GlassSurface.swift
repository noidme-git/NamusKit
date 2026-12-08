import SwiftUI

/// A glass surface: regular or clear Liquid Glass, tinted with a tone, reacting to touch, dimmed. It is a plain value,
/// as SwiftUI's `Glass` is, and the `glassSurface(_:in:)` modifier draws it, as `glassEffect(_:in:)` draws `Glass`.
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
/// The surface colours its content for what it actually draws: white on clear glass, the tone's content colour on
/// tinted regular glass, and the content's own colour on regular glass. Clear glass takes a tint white reads on, so
/// its content reads however strongly the tint shows. It adapts to accessibility settings: with
/// Reduce Transparency it becomes a solid surface of the theme, filled with its tint or outlined by the separator,
/// with the theme's text colours; with Increase Contrast, clear glass becomes regular glass.
public struct GlassSurface: Sendable, Hashable {
    /// Whether the glass is clear rather than regular.
    var isClear: Bool
    /// The tone the glass is tinted with, if any.
    var tint: Tone?
    /// Whether the glass reacts to touch and pointer.
    var isInteractive: Bool
    /// The opacity of the black layer beneath the glass.
    var dimming: Double

    /// Regular glass: blurs what's behind it so text on it reads. For most floating surfaces.
    public static let regular = GlassSurface(isClear: false, tint: nil, isInteractive: false, dimming: 0)

    /// Clear glass, for surfaces over photos and video, with a black layer at 35% beneath it, as Apple suggests for
    /// bright content. Content on it is white, tinted or not.
    public static let clear = GlassSurface(isClear: true, tint: nil, isInteractive: false, dimming: 0.35)

    /// This glass tinted with `tone`. Regular glass takes the tone's fill, and its content the tone's content colour.
    /// On clear glass the content stays white, which the dimming beneath is there for, so the tint is the fill
    /// deepened in its own hue as far as white needs: a bright green or orange darkens, a deep blue stays as it is.
    public func tinted(_ tone: Tone = .accent) -> GlassSurface {
        var glass = self
        glass.tint = tone
        return glass
    }

    /// This glass, reacting to touch and pointer as a control does. Use it only on views that respond to input.
    public func interactive(_ isInteractive: Bool = true) -> GlassSurface {
        var glass = self
        glass.isInteractive = isInteractive
        return glass
    }

    /// This glass with a black layer at `opacity` beneath it, from 0 (none) to 1. Over bright content, white text
    /// needs about 55% to reach 4.5:1 and icons about 45% to reach 3:1.
    public func dimmed(_ opacity: Double) -> GlassSurface {
        var glass = self
        glass.dimming = min(max(opacity, 0), 1)
        return glass
    }
}

// MARK: - What a surface draws

extension GlassSurface {
    /// What a surface draws, given the accessibility settings it is drawn with.
    enum Rendering: Hashable {
        /// Liquid Glass, regular or clear, with a black layer of `dimming` beneath it.
        case glass(isClear: Bool, dimming: Double)
        /// An opaque surface, for Reduce Transparency.
        case solid

        /// The opacity of the black layer beneath the surface.
        var dimming: Double {
            guard case let .glass(_, dimming) = self else { return 0 }
            return dimming
        }
    }

    /// What this glass draws with Reduce Transparency on or off, at `contrast`.
    func rendering(reduceTransparency: Bool, contrast: ColorSchemeContrast) -> Rendering {
        if reduceTransparency {
            return .solid
        }
        if isClear && contrast == .increased {
            return .glass(isClear: false, dimming: 0)
        }
        return .glass(isClear: isClear, dimming: dimming)
    }

    /// This glass as it carries content of `kind`.
    ///
    /// A disabled control's glass is neutral and doesn't react to touch. Destructive content turns tinted glass and
    /// clear glass to danger: over a photo a coloured label wouldn't read, so clear glass shows the role in its tint
    /// and keeps its content white. On untinted regular glass the content takes danger's colour instead.
    func carrying(_ kind: GlassContentKind) -> GlassSurface {
        var glass = self
        switch kind {
        case .standard:
            break
        case .destructive:
            if tint != nil || isClear {
                glass.tint = .danger
            }
        case .disabled:
            glass.tint = nil
            glass.isInteractive = false
        }
        return glass
    }

    /// The tint of clear glass from a tone's `fill`: the fill itself if white reads on it, else the fill deepened in
    /// its own hue until white does. Content on clear glass is white, and the tint may show at full strength.
    static func clearTint(from fill: SRGBColor, in appearance: Appearance) -> SRGBColor {
        let requirement: ContrastRequirement = appearance.isIncreasedContrast ? .enhancedText : .text
        return fill.adjusted(toReach: requirement.minimumRatio + PaletteGenerator.margin, against: [.white])
    }
}

/// What a glass surface carries, so that it can colour it to read on what it draws.
enum GlassContentKind: Hashable, CaseIterable {
    /// Content of the app's own: text, symbols, a control's label.
    case standard
    /// The label of a control that deletes or ends something.
    case destructive
    /// The label of a disabled control.
    case disabled
}

/// The colour of the content on a glass surface.
enum GlassForeground<Value> {
    /// The content's own colour, at `opacity`: on regular glass, which adapts to what's behind it as the system's
    /// colours do.
    case own(opacity: Double)
    /// White at `opacity`: on clear glass, whose dimming is there for white.
    case white(opacity: Double)
    /// A colour of the palette that reads on what the surface draws.
    case palette(Value)
}

extension GlassForeground: Equatable where Value: Equatable {}

extension GlassForeground where Value == Color {
    /// The style the surface gives its content.
    var shapeStyle: AnyShapeStyle {
        switch self {
        case .own(let opacity) where opacity == 1: AnyShapeStyle(.foreground)
        case .own(let opacity): AnyShapeStyle(ForegroundStyle().opacity(opacity))
        case .white(let opacity): AnyShapeStyle(Color.white.opacity(opacity))
        case .palette(let color): AnyShapeStyle(color)
        }
    }
}

/// The colours a glass surface is drawn with, from any palette: the surface reads them from a `Palette<Color>` and the
/// theme's clear-glass tints, and the tests measure them on a `Palette<SRGBColor>` and the tints of one appearance.
///
/// The content's colour follows what the surface draws, not the glass it was asked for: accessibility settings turn
/// clear glass into regular glass, and any glass into a solid surface.
struct GlassSurfaceColors<Value> {
    /// The colour the glass is tinted with, or `nil`.
    let tint: Value?
    /// The opaque fill drawn in place of glass with Reduce Transparency, or `nil` on glass.
    let solidFill: Value?
    /// The outline around an untinted solid surface, or `nil`.
    let outline: Value?
    /// The colour of the content.
    let foreground: GlassForeground<Value>

    /// The opacity of a disabled control's label on glass. On the solid surface it takes the secondary text colour,
    /// which reads there.
    static var disabledOpacity: Double { 0.5 }

    /// The colours of `glass` carrying content of `kind`, drawn as `rendering` (the glass's rendering under the
    /// current settings), in `palette`, with `clearTint` giving a tone's tint on clear glass.
    init(
        glass: GlassSurface,
        carrying kind: GlassContentKind,
        rendering: GlassSurface.Rendering,
        palette: Palette<Value>,
        clearTint: (Tone) -> Value
    ) {
        let toneName = glass.carrying(kind).tint
        let tone = toneName.map { palette[$0] }
        let opacity = kind == .disabled ? Self.disabledOpacity : 1
        switch rendering {
        case .solid:
            tint = nil
            solidFill = tone?.fill ?? palette.surface
            outline = tone == nil ? palette.separator : nil
            foreground = .palette(tone?.onFill ?? Self.text(for: kind, in: palette))
        case .glass(isClear: true, _):
            tint = toneName.map(clearTint)
            solidFill = nil
            outline = nil
            foreground = .white(opacity: opacity)
        case .glass(isClear: false, _):
            tint = tone?.fill
            solidFill = nil
            outline = nil
            if let tone {
                foreground = .palette(tone.onFill)
            } else if kind == .destructive {
                foreground = .palette(palette.danger.text)
            } else {
                foreground = .own(opacity: opacity)
            }
        }
    }

    /// The text colour of content of `kind` on the palette's surface.
    private static func text(for kind: GlassContentKind, in palette: Palette<Value>) -> Value {
        switch kind {
        case .standard: palette.primaryText
        case .destructive: palette.danger.text
        case .disabled: palette.secondaryText
        }
    }
}

// MARK: - The modifier

extension View {
    /// Draws this view on `glass`, in `shape`, following the theme and accessibility settings.
    ///
    /// Apply it after the view's padding and frame, as with any background. Place neighbouring glass surfaces in one
    /// `GlassEffectContainer`, so they are drawn together and can blend: glass can't sample other glass.
    ///
    /// - Parameters:
    ///   - glass: Regular or clear glass, and how it's tinted, dimmed and whether it reacts to touch.
    ///   - shape: The surface's shape. A capsule by default.
    public func glassSurface(_ glass: GlassSurface = .regular, in shape: some Shape = Capsule()) -> some View {
        glassSurface(glass, in: shape, carrying: .standard)
    }

    /// Draws this view on `glass` carrying content of `kind`, such as a destructive or disabled control's label,
    /// coloured to read on what the surface draws.
    func glassSurface(_ glass: GlassSurface, in shape: some Shape, carrying kind: GlassContentKind) -> some View {
        modifier(GlassSurfaceModifier(glass: glass, shape: shape, contentKind: kind))
    }
}

/// Draws glass, or a solid surface with Reduce Transparency, in one view structure: switching between them changes
/// values, not views, so the content keeps its identity and state.
private struct GlassSurfaceModifier<SurfaceShape: Shape>: ViewModifier {
    let glass: GlassSurface
    let shape: SurfaceShape
    let contentKind: GlassContentKind

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let rendering = glass.rendering(reduceTransparency: reduceTransparency, contrast: contrast)
        let colors = GlassSurfaceColors(
            glass: glass,
            carrying: contentKind,
            rendering: rendering,
            palette: theme.palette,
            clearTint: { theme.clearGlassTint($0) }
        )
        content
            .foregroundStyle(colors.foreground.shapeStyle)
            .background(colors.solidFill ?? .clear, in: shape)
            .overlay(shape.stroke(colors.outline ?? .clear, lineWidth: 1))
            .glassEffect(liquidGlass(rendering, tint: colors.tint), in: shape)
            .background(Color.black.opacity(rendering.dimming), in: shape)
    }

    /// Liquid Glass for `rendering`, or none for the solid surface.
    private func liquidGlass(_ rendering: GlassSurface.Rendering, tint: Color?) -> Glass {
        guard case let .glass(isClear, _) = rendering else { return .identity }
        let liquidGlass: Glass = isClear ? .clear : .regular
        return liquidGlass.tint(tint).interactive(glass.carrying(contentKind).isInteractive)
    }
}
