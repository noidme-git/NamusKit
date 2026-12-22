import SwiftUI
import Testing
@testable import NamusKitUI

struct GlassSurfaceColorsTests {
    /// Regular and clear glass, untinted and tinted with each tone.
    static let surfaces: [GlassSurface] = [.regular, .clear] + Tone.allCases.flatMap { tone in
        [GlassSurface.regular.tinted(tone), .clear.tinted(tone)]
    }

    /// A mid-grey photo, as most are: the brightest picture is white.
    static let midGrey: SRGBColor = 0x808080

    /// `picture` under the black layer of `rendering`.
    static func picture(_ picture: SRGBColor, under rendering: GlassSurface.Rendering) -> SRGBColor {
        SRGBColor.black.composited(over: picture, opacity: rendering.dimming)
    }

    /// The colours of `glass` carrying `kind` in the standard theme's `appearance`, as the surface draws them.
    static func colors(
        _ glass: GlassSurface,
        carrying kind: SurfaceContent,
        reduceTransparency: Bool = false,
        in appearance: Appearance
    ) -> (colors: GlassSurfaceColors<SRGBColor>, rendering: GlassSurface.Rendering) {
        let theme = Theme.glass
        let rendering = glass.rendering(reduceTransparency: reduceTransparency, contrast: appearance.contrast)
        let colors = GlassSurfaceColors(
            glass: glass,
            carrying: kind,
            rendering: rendering,
            opacities: theme.opacities,
            palette: theme.palette(for: appearance),
            clearTint: { theme.clearGlassTint($0, in: appearance) }
        )
        return (colors, rendering)
    }

    /// The lowest contrast of the content where the kit can measure it: on the solid surface; on a tone's fill for
    /// tinted regular glass; on the palette's surface for untinted regular glass (it stands in for the glass); and on
    /// clear glass, over a mid-grey photo under its dimming and on its tint at full strength, since how strongly a
    /// tint shows depends on what's behind it (the brightest picture is measured on its own, below). `nil` for content
    /// that keeps its own colour.
    static func contrast(
        of colors: GlassSurfaceColors<SRGBColor>,
        on rendering: GlassSurface.Rendering,
        in palette: Palette<SRGBColor>
    ) -> Double? {
        switch colors.foreground {
        case .own:
            return nil
        case .white(let opacity):
            let backdrops = [Self.picture(Self.midGrey, under: rendering)] + (colors.tint.map { [$0] } ?? [])
            return backdrops.map { backdrop in
                SRGBColor.white.composited(over: backdrop, opacity: opacity).contrastRatio(with: backdrop)
            }.min()
        case .palette(let color):
            return color.contrastRatio(with: colors.solidFill ?? colors.tint ?? palette.surface)
        }
    }

    @Test("Every glass, kind of content and setting draws content that reads", arguments: Appearance.allCases)
    func contentReads(appearance: Appearance) {
        let palette = Theme.glass.palette(for: appearance)
        let text: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for glass in Self.surfaces {
            for kind in SurfaceContent.allCases {
                for reduceTransparency in [false, true] {
                    let (colors, rendering) = Self.colors(
                        glass, carrying: kind, reduceTransparency: reduceTransparency, in: appearance
                    )
                    let ratio = Self.contrast(of: colors, on: rendering, in: palette)
                    let drawn = "\(glass) carrying \(kind) as \(rendering) in \(appearance): \(colors.foreground)"
                    switch (rendering, colors.foreground) {
                    case (.solid, .palette), (.glass(isClear: false, _), .palette):
                        #expect(text.isMet(by: ratio ?? 0), "\(drawn), \(ratio ?? 0)")
                    case (.glass(isClear: true, _), .white(let opacity)):
                        let needed: ContrastRequirement = kind == .disabled ? .nonText : .text
                        #expect(opacity == kind.opacity(in: .standard))
                        #expect(needed.isMet(by: ratio ?? 0), "\(drawn), \(ratio ?? 0)")
                    case (.glass(isClear: false, _), .own(let opacity)):
                        #expect(opacity == kind.opacity(in: .standard))
                        #expect(glass.carrying(kind).tint == nil, "\(drawn)")
                    default:
                        Issue.record("Unexpected content colour: \(drawn)")
                    }
                }
            }
        }
    }

    /// White read 2.22:1 on success's fill and 2.31:1 on warning's, which carry dark content; in the dark, 3.52:1 on
    /// the accent's and 3.57:1 on danger's. Clear glass's tint is deepened until white reads on it, in its own hue.
    @Test("Clear glass is tinted with a shade of the tone that white reads on", arguments: Appearance.allCases)
    func clearTintsCarryWhite(appearance: Appearance) {
        let theme = Theme.glass
        let palette = theme.palette(for: appearance)
        let text: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for tone in Tone.allCases {
            let fill = palette[tone].fill
            let tint = theme.clearGlassTint(tone, in: appearance)
            #expect(text.isMet(by: SRGBColor.white.contrastRatio(with: tint)), "\(tone): \(tint)")
            #expect(AccentSweep.hueDistance(OKLCH(tint).hue, OKLCH(fill).hue) < 0.05, "\(tone): \(tint) from \(fill)")
            if text.isMet(by: SRGBColor.white.contrastRatio(with: fill) - PaletteGenerator.margin) {
                #expect(tint == fill, "\(tone): a fill white already reads on is kept")
            }
        }
    }

    @Test("Any brand's clear-glass tints carry white", arguments: AccentSweep.seeds.prefix(40))
    func anyBrandsClearTintsCarryWhite(accent: SRGBColor) {
        let theme = Theme(brand: Brand(accent: accent, success: accent, warning: accent, danger: accent))
        for appearance in Appearance.allCases {
            let text: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
            for tone in Tone.allCases {
                let tint = theme.clearGlassTint(tone, in: appearance)
                #expect(text.isMet(by: SRGBColor.white.contrastRatio(with: tint)), "\(accent) \(tone) in \(appearance)")
            }
        }
    }

    /// A Delete button over a photo: danger's text colour read 1.34:1 (light) and 2.52:1 (dark) on a mid-grey photo
    /// under the dimming, where white reads 7.69:1.
    @Test("A destructive label on clear glass stays white, and the glass turns to a red white reads on", arguments: [
        Appearance.light, .dark
    ])
    func destructiveOnClearGlass(appearance: Appearance) {
        let palette = Theme.glass.palette(for: appearance)
        let (colors, rendering) = Self.colors(.clear, carrying: .destructive, in: appearance)
        #expect(colors.foreground == .white(opacity: 1))
        #expect(colors.tint == Theme.glass.clearGlassTint(.danger, in: appearance))
        let photo = Self.picture(Self.midGrey, under: rendering)
        #expect(SRGBColor.white.contrastRatio(with: photo) > 7.6)
        #expect(SRGBColor.white.contrastRatio(with: colors.tint ?? .white) >= 4.5)
        #expect(palette.danger.text.contrastRatio(with: photo) < ContrastRequirement.nonText.minimumRatio)
    }

    /// Clear glass lays black at 35% under what it carries, as Apple suggests, and keeps its words white: on the
    /// brightest picture, white, they read about 2.4:1, where text needs 4.5:1 and the kit's legibility scrim dims to
    /// 54%. Dimming clear glass as far changes how every surface over media looks, which waits for a decision; until
    /// then the gap is a known issue here, and once it closes this test fails, so the known issue goes with it.
    @Test("White words on clear glass read on the brightest picture", arguments: [Appearance.light, .dark])
    func clearGlassOnTheBrightestPicture(appearance: Appearance) {
        for glass in Self.surfaces where glass.isClear {
            for kind in [SurfaceContent.standard, .destructive] {
                let (colors, rendering) = Self.colors(glass, carrying: kind, in: appearance)
                #expect(colors.foreground == .white(opacity: 1), "\(glass) carrying \(kind)")
                let ratio = SRGBColor.white.contrastRatio(with: Self.picture(.white, under: rendering))
                withKnownIssue("Clear glass dims the picture to 35%, short of what white words need on a white one") {
                    #expect(ContrastRequirement.text.isMet(by: ratio), "\(glass) carrying \(kind): \(ratio)")
                }
            }
        }
    }

    @Test("The label follows what the surface draws, not the glass it was asked for")
    func followsTheRendering() {
        let palette = Theme.glass.palette(for: .light)
        func colors(
            _ glass: GlassSurface,
            reduceTransparency: Bool = false,
            contrast: ColorSchemeContrast = .standard
        ) -> GlassSurfaceColors<SRGBColor> {
            Self.colors(
                glass,
                carrying: .destructive,
                reduceTransparency: reduceTransparency,
                in: Appearance(colorScheme: .light, contrast: contrast)
            ).colors
        }
        let increased = Theme.glass.palette(for: Appearance(colorScheme: .light, contrast: .increased))
        // Increase Contrast makes clear glass regular: the danger fill, with its content colour.
        #expect(colors(.clear, contrast: .increased).tint == increased.danger.fill)
        #expect(colors(.clear, contrast: .increased).foreground == .palette(increased.danger.onFill))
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
        let palette = Theme.glass.palette(for: .dark)
        let clear = Self.colors(.clear.tinted(.warning), carrying: .standard, in: .dark).colors
        #expect(clear.foreground == .white(opacity: 1))
        #expect(clear.tint == Theme.glass.clearGlassTint(.warning, in: .dark))
        #expect(Self.colors(.regular, carrying: .standard, in: .dark).colors.foreground == .own(opacity: 1))
        let tinted = Self.colors(.regular.tinted(), carrying: .standard, in: .dark).colors
        #expect(tinted.tint == palette.accent.fill)
        #expect(tinted.foreground == .palette(palette.accent.onFill))
        let solid = Self.colors(.regular, carrying: .standard, reduceTransparency: true, in: .dark).colors
        #expect(solid.foreground == .palette(palette.primaryText))
    }

    @Test("A disabled control's glass is neutral and still, and its label faded")
    func disabledContent() {
        let glass = GlassSurface.regular.tinted(.success).interactive()
        #expect(glass.carrying(.disabled).tint == nil)
        #expect(glass.carrying(.disabled).isInteractive == false)
        let palette = Theme.glass.palette(for: .light)
        let solid = Self.colors(glass, carrying: .disabled, reduceTransparency: true, in: .light).colors
        #expect(solid.solidFill == palette.surface)
        #expect(solid.foreground == .palette(palette.secondaryText))
        let regular = Self.colors(glass, carrying: .disabled, in: .light).colors
        #expect(regular.tint == nil)
        #expect(regular.foreground == .own(opacity: SurfaceContent.disabled.opacity(in: .standard)))
    }

    @Test("Destructive content turns tinted and clear glass to danger; untinted regular glass keeps its look")
    func destructiveTint() {
        #expect(GlassSurface.regular.tinted().carrying(.destructive).tint == .danger)
        #expect(GlassSurface.clear.tinted(.success).carrying(.destructive).tint == .danger)
        #expect(GlassSurface.clear.carrying(.destructive).tint == .danger)
        #expect(GlassSurface.regular.carrying(.destructive).tint == nil)
        #expect(GlassSurface.regular.tinted(.success).carrying(.standard).tint == .success)
        #expect(GlassSurface.clear.interactive().carrying(.standard) == .clear.interactive())
    }

    /// A button's role and state, and what its label is to the glass it sits on.
    struct LabelCase: Sendable {
        var role: ButtonRole?
        var isEnabled = true
        var kind: SurfaceContent
    }

    @Test("A button's label is disabled whatever its role, else destructive or standard", arguments: [
        LabelCase(role: nil, kind: .standard),
        LabelCase(role: .destructive, kind: .destructive),
        LabelCase(role: .cancel, kind: .standard),
        LabelCase(role: .destructive, isEnabled: false, kind: .disabled),
        LabelCase(role: nil, isEnabled: false, kind: .disabled)
    ])
    func buttonLabels(of label: LabelCase) {
        #expect(SurfaceContent(role: label.role, isEnabled: label.isEnabled) == label.kind)
    }
}
