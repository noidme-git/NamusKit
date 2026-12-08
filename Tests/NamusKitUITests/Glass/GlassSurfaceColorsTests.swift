import SwiftUI
import Testing
@testable import NamusKitUI

struct GlassSurfaceColorsTests {
    /// Regular and clear glass, untinted and tinted with each tone.
    static let styles: [GlassSurfaceStyle] = [.regular, .clear] + Tone.allCases.flatMap { tone in
        [GlassSurfaceStyle.regular.tinted(tone), .clear.tinted(tone)]
    }

    /// A mid-grey photo under the black layer of `rendering`.
    static func photo(under rendering: GlassSurfaceStyle.Rendering) -> SRGBColor {
        SRGBColor.black.composited(over: 0x808080, opacity: rendering.dimming)
    }

    /// The contrast of the content where the kit can measure it: on the solid surface, on a tone's fill for tinted
    /// glass, on the palette's surface for untinted regular glass (it stands in for the glass), and over a mid-grey
    /// photo under clear glass's dimming. `nil` for content that keeps its own colour.
    static func contrast(
        of colors: GlassSurfaceColors<SRGBColor>,
        on rendering: GlassSurfaceStyle.Rendering,
        in palette: Palette<SRGBColor>
    ) -> Double? {
        switch colors.foreground {
        case .own:
            return nil
        case .white(let opacity):
            let backdrop = Self.photo(under: rendering)
            return SRGBColor.white.composited(over: backdrop, opacity: opacity).contrastRatio(with: backdrop)
        case .palette(let color):
            return color.contrastRatio(with: colors.solidFill ?? colors.tint ?? palette.surface)
        }
    }

    @Test("Every style, kind of content and setting draws content that reads", arguments: Appearance.allCases)
    func contentReads(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        let text: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for style in Self.styles {
            for kind in GlassContentKind.allCases {
                for reduceTransparency in [false, true] {
                    let rendering = style.rendering(
                        reduceTransparency: reduceTransparency, contrast: appearance.contrast
                    )
                    let colors = GlassSurfaceColors(
                        style: style, carrying: kind, rendering: rendering, palette: palette
                    )
                    let ratio = Self.contrast(of: colors, on: rendering, in: palette)
                    let drawn = "\(style) carrying \(kind) as \(rendering) in \(appearance): \(colors.foreground)"
                    switch (rendering, colors.foreground) {
                    case (.solid, .palette), (.glass(isClear: false, _), .palette):
                        #expect(text.isMet(by: ratio ?? 0), "\(drawn), \(ratio ?? 0)")
                    case (.glass(isClear: true, _), .white(let opacity)):
                        let needed: ContrastRequirement = kind == .disabled ? .nonText : .text
                        #expect(opacity == (kind == .disabled ? GlassSurfaceColors<SRGBColor>.disabledOpacity : 1))
                        #expect(needed.isMet(by: ratio ?? 0), "\(drawn), \(ratio ?? 0)")
                    case (.glass(isClear: false, _), .own(let opacity)):
                        #expect(opacity == (kind == .disabled ? GlassSurfaceColors<SRGBColor>.disabledOpacity : 1))
                        #expect(style.carrying(kind).tint == nil, "\(drawn)")
                    default:
                        Issue.record("Unexpected content colour: \(drawn)")
                    }
                }
            }
        }
    }

    /// A Delete button over a photo: danger's text colour read 1.34:1 (light) and 2.52:1 (dark) on a mid-grey photo
    /// under the dimming, where white reads 7.69:1.
    @Test("A destructive label on clear glass stays white, and the glass turns to danger", arguments: [
        Appearance.light, .dark
    ])
    func destructiveOnClearGlass(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        let rendering = GlassSurfaceStyle.clear.rendering(reduceTransparency: false, contrast: .standard)
        let colors = GlassSurfaceColors(style: .clear, carrying: .destructive, rendering: rendering, palette: palette)
        #expect(colors.foreground == .white(opacity: 1))
        #expect(colors.tint == palette.danger.fill)
        let photo = Self.photo(under: rendering)
        #expect(SRGBColor.white.contrastRatio(with: photo) > 7.6)
        #expect(palette.danger.text.contrastRatio(with: photo) < ContrastRequirement.nonText.minimumRatio)
    }

    @Test("The label follows what the surface draws, not the style it was asked for")
    func followsTheRendering() {
        let palette = Theme.standard.palette(for: .light)
        func colors(
            _ style: GlassSurfaceStyle,
            reduceTransparency: Bool = false,
            contrast: ColorSchemeContrast = .standard
        ) -> GlassSurfaceColors<SRGBColor> {
            let rendering = style.rendering(reduceTransparency: reduceTransparency, contrast: contrast)
            return GlassSurfaceColors(style: style, carrying: .destructive, rendering: rendering, palette: palette)
        }
        // Increase Contrast makes clear glass regular: the danger tint stays, with its content colour.
        #expect(colors(.clear, contrast: .increased).foreground == .palette(palette.danger.onFill))
        // Reduce Transparency makes it solid: danger's fill and content colour.
        let solid = colors(.clear, reduceTransparency: true)
        #expect(solid.solidFill == palette.danger.fill)
        #expect(solid.foreground == .palette(palette.danger.onFill))
        #expect(solid.outline == nil)
        // Untinted regular glass keeps its look and colours the label instead, also when it turns solid.
        #expect(colors(.regular).tint == nil)
        #expect(colors(.regular).foreground == .palette(palette.danger.text))
        let solidRegular = colors(.regular, reduceTransparency: true)
        #expect(solidRegular.solidFill == palette.surface)
        #expect(solidRegular.outline == palette.separator)
        #expect(solidRegular.foreground == .palette(palette.danger.text))
    }

    @Test("Standard content is white on clear glass, its own colour on regular glass, the theme's text on solid")
    func standardContent() {
        let palette = Theme.standard.palette(for: .dark)
        let clear = GlassSurfaceColors(
            style: .clear.tinted(.warning), carrying: .standard, rendering: .glass(isClear: true, dimming: 0.35),
            palette: palette
        )
        #expect(clear.foreground == .white(opacity: 1))
        #expect(clear.tint == palette.warning.fill)
        let regular = GlassSurfaceColors(
            style: .regular, carrying: .standard, rendering: .glass(isClear: false, dimming: 0), palette: palette
        )
        #expect(regular.foreground == .own(opacity: 1))
        let tinted = GlassSurfaceColors(
            style: .regular.tinted(), carrying: .standard, rendering: .glass(isClear: false, dimming: 0),
            palette: palette
        )
        #expect(tinted.foreground == .palette(palette.accent.onFill))
        let solid = GlassSurfaceColors(style: .regular, carrying: .standard, rendering: .solid, palette: palette)
        #expect(solid.foreground == .palette(palette.primaryText))
    }

    @Test("A disabled control's glass is neutral and still, and its label faded")
    func disabledContent() {
        let style = GlassSurfaceStyle.regular.tinted(.success).interactive()
        #expect(style.carrying(.disabled).tint == nil)
        #expect(style.carrying(.disabled).isInteractive == false)
        let palette = Theme.standard.palette(for: .light)
        let solid = GlassSurfaceColors(style: style, carrying: .disabled, rendering: .solid, palette: palette)
        #expect(solid.solidFill == palette.surface)
        #expect(solid.foreground == .palette(palette.secondaryText))
        let regular = GlassSurfaceColors(
            style: style, carrying: .disabled, rendering: .glass(isClear: false, dimming: 0), palette: palette
        )
        #expect(regular.tint == nil)
        #expect(regular.foreground == .own(opacity: GlassSurfaceColors<SRGBColor>.disabledOpacity))
    }

    @Test("Destructive content turns tinted and clear glass to danger; untinted regular glass keeps its look")
    func destructiveTint() {
        #expect(GlassSurfaceStyle.regular.tinted().carrying(.destructive).tint == .danger)
        #expect(GlassSurfaceStyle.clear.tinted(.success).carrying(.destructive).tint == .danger)
        #expect(GlassSurfaceStyle.clear.carrying(.destructive).tint == .danger)
        #expect(GlassSurfaceStyle.regular.carrying(.destructive).tint == nil)
        #expect(GlassSurfaceStyle.regular.tinted(.success).carrying(.standard).tint == .success)
        #expect(GlassSurfaceStyle.clear.interactive().carrying(.standard) == .clear.interactive())
    }

    /// A button's role and state, and what its label is to the glass it sits on.
    struct LabelCase: Sendable {
        var role: ButtonRole?
        var isEnabled = true
        var kind: GlassContentKind
    }

    @Test("A button's label is disabled whatever its role, else destructive or standard", arguments: [
        LabelCase(role: nil, kind: .standard),
        LabelCase(role: .destructive, kind: .destructive),
        LabelCase(role: .cancel, kind: .standard),
        LabelCase(role: .destructive, isEnabled: false, kind: .disabled),
        LabelCase(role: nil, isEnabled: false, kind: .disabled)
    ])
    func buttonLabels(of label: LabelCase) {
        #expect(GlassContentKind(role: label.role, isEnabled: label.isEnabled) == label.kind)
    }
}
