import SwiftUI

/// A glass surface: regular or clear Liquid Glass, tinted with a tone, dimmed. It's a plain value, as SwiftUI's `Glass`
/// is, that a theme maps surface roles to: ``Theme/SurfaceMaterial/glass(_:)``.
///
/// Glass belongs on the layer that floats over content: bars, floating controls, menus. Use ``regular`` for most
/// surfaces, and ``clear`` only over photos, video and other rich backgrounds; clear glass lays a dark dimming layer
/// beneath itself for the white it draws its content in, as dark as ``dimmed(_:)`` makes it. Where words over media
/// must read at 7:1, dim it further:
///
/// ```swift
/// var surfaces = Theme.Surfaces.glass
/// surfaces[.overlayOnMedia] = .glass(.clear.dimmed(0.66))
/// ```
///
/// The surface colours its content for what it actually draws: white on clear glass, the tone's content colour on
/// tinted regular glass, and the content's own colour on regular glass. Clear glass takes a tint white reads on, so
/// its content reads however strongly the tint shows. It adapts to accessibility settings: with Reduce Transparency
/// it becomes a solid surface of the theme, filled with its tint or outlined by the separator, with the theme's text
/// colours; with Increase Contrast, clear glass becomes regular glass. Glass reacts to touch where the surface is a
/// control.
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

    /// Clear glass, for surfaces over photos and video, with a black layer at 54% beneath it: as far as white words
    /// need to read at 4.5:1 on the brightest picture, as `legibilityScrim(edge:)` dims for them.
    /// Content on it is white, tinted or not, so it reads on any picture.
    public static let clear = GlassSurface(
        isClear: true,
        tint: nil,
        isInteractive: false,
        dimming: dimming(forWhiteReaching: .text)
    )

    /// This glass tinted with `tone`. Regular glass takes the tone's fill, and its content the tone's content colour.
    /// On clear glass the content stays white, which the dimming beneath is there for, so the tint is the fill
    /// deepened in its own hue as far as white needs: a bright green or orange darkens, a deep blue stays as it is.
    public func tinted(_ tone: Tone = .accent) -> GlassSurface {
        var glass = self
        glass.tint = tone
        return glass
    }

    /// This glass, reacting to touch and pointer as a control does: what a surface people act on draws.
    func interactive(_ isInteractive: Bool = true) -> GlassSurface {
        var glass = self
        glass.isInteractive = isInteractive
        return glass
    }

    /// This glass with a black layer at `opacity` beneath it, from 0 (none) to 1. On the brightest pictures, white
    /// text needs 54% to reach 4.5:1, or 66% to reach 7:1, and icons need 43% to reach 3:1.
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
    func carrying(_ kind: SurfaceContent) -> GlassSurface {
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
        let requirement = ContrastRequirement.text(in: appearance)
        return fill.adjusted(toReach: requirement.minimumRatio + PaletteGenerator.margin, against: [.white])
    }
}

// MARK: - How dark white needs it

extension GlassSurface {
    /// How finely ``dimming(forWhiteReaching:)`` searches: whole percents.
    static let dimmingStep = 0.01

    /// The least black, in whole percents, laid over the brightest picture, white, under which white reaches
    /// `requirement`, with the palettes' margin; 1 if none does: 54% for text at 4.5:1, 66% at 7:1, and 43% for marks
    /// at 3:1. The one rule for how dark what lies under white words and marks over a photo or a video must be, which
    /// a legibility scrim takes.
    static func dimming(forWhiteReaching requirement: ContrastRequirement) -> Double {
        let target = requirement.minimumRatio + PaletteGenerator.margin
        let steps = Int((1 / dimmingStep).rounded())
        for step in 0...steps {
            let opacity = Double(step) * dimmingStep
            if SRGBColor.white.contrastRatio(with: brightestPicture(dimmedBy: opacity)) >= target {
                return opacity
            }
        }
        return 1
    }

    /// The brightest picture, white, under black at `opacity`: what a dimming leaves of it.
    static func brightestPicture(dimmedBy opacity: Double) -> SRGBColor {
        SRGBColor.black.composited(over: .white, opacity: opacity)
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
    let foreground: SurfaceForeground<Value>

    /// The colours of `glass` carrying content of `kind`, drawn as `rendering` (the glass's rendering under the
    /// current settings), with disabled content faded as `opacities` says, in `palette`, with `clearTint` giving a
    /// tone's tint on clear glass.
    init(
        glass: GlassSurface,
        carrying kind: SurfaceContent,
        rendering: GlassSurface.Rendering,
        opacities: Theme.Opacities,
        palette: Palette<Value>,
        clearTint: (Tone) -> Value
    ) {
        let toneName = glass.carrying(kind).tint
        let tone = toneName.map { palette[$0] }
        let opacity = kind.opacity(in: opacities)
        switch rendering {
        case .solid:
            tint = nil
            solidFill = tone?.fill ?? palette.surface
            outline = tone == nil ? palette.separator : nil
            foreground = .palette(tone?.onFill ?? kind.text(in: palette))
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
}
