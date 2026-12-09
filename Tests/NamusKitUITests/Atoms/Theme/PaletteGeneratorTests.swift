import SwiftUI
import Testing
@testable import NamusKitUI

struct PaletteGeneratorTests {
    @Test("The standard theme is the system's greys")
    func standardSurfaces() {
        let light = Theme.standard.palette(for: .light)
        #expect(light.background == 0xFFFFFF)
        #expect(light.groupedBackground == 0xF2F2F7)
        #expect(light.surface == 0xFFFFFF)
        #expect(light.secondarySurface == 0xF2F2F7)
        #expect(light.fill == 0xE5E5EA)
        #expect(light.separator == 0xC6C6C8)
        #expect(light.primaryText == .black)

        let dark = Theme.standard.palette(for: .dark)
        #expect(dark.background == 0x000000)
        #expect(dark.groupedBackground == 0x000000)
        #expect(dark.surface == 0x1C1C1E)
        #expect(dark.secondarySurface == 0x1C1C1E)
        #expect(dark.fill == 0x2C2C2E)
        #expect(dark.separator == 0x38383A)
        #expect(dark.primaryText == .white)
    }

    @Test("Increase Contrast uses the system's stronger greys")
    func increasedContrastSurfaces() {
        let light = Theme.standard.palette(for: Appearance(colorScheme: .light, contrast: .increased))
        #expect(light.groupedBackground == 0xEBEBF0)
        #expect(light.fill == 0xD8D8DC)
        #expect(light.separator == 0x9E9EA3)
        let dark = Theme.standard.palette(for: Appearance(colorScheme: .dark, contrast: .increased))
        #expect(dark.surface == 0x242426)
        #expect(dark.separator == 0x5A5A5E)
    }

    @Test("The neutral text colours are true greys", arguments: Appearance.allCases)
    func neutralGreys(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        for grey in [palette.primaryText, palette.secondaryText, palette.icon, palette.outline] {
            #expect(grey.red == grey.green && grey.green == grey.blue, "\(grey) in \(appearance)")
        }
    }

    /// The edge of a control should be seen, but no heavier than it needs to be: a paler grey wouldn't read.
    @Test("The outline is the palest grey that reads on every neutral surface", arguments: Appearance.allCases)
    func palestOutline(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedLargeText : .nonText
        let surfaces = [
            palette.background, palette.groupedBackground, palette.surface, palette.secondarySurface, palette.fill
        ]
        #expect(requirement.isMet(by: palette.outline.lowestContrast(against: surfaces)))
        // A step closer to the surfaces: lighter on light ones, darker on dark ones.
        let outline = OKLCH(palette.outline)
        let step = appearance.colorScheme == .dark ? -0.02 : 0.02
        let paler = outline.with(lightness: outline.lightness + step).srgb
        #expect(requirement.isMet(by: paler.lowestContrast(against: surfaces)) == false, "\(paler) in \(appearance)")
    }

    @Test("Every pair of the standard theme reads, in every appearance")
    func standardReads() {
        let failures = Theme.standard.contrastFailures()
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }

    @Test("A theme from any accent reads, with neutral or tinted surfaces", arguments: AccentSweep.seeds)
    func anyAccentReads(accent: SRGBColor) {
        for tintsSurfaces in [false, true] {
            let failures = Theme(brand: Brand(accent: accent, tintsSurfaces: tintsSurfaces)).contrastFailures()
            #expect(failures.isEmpty, "tinted: \(tintsSurfaces); the first failures: \(failures.prefix(3))")
        }
    }

    @Test("Any status colours read too", arguments: [0x000000, 0xFFFFFF, 0xFFEB3B, 0x00FFFF, 0x8B0000] as [SRGBColor])
    func anyStatusColoursRead(seed: SRGBColor) {
        let brand = Brand(accent: 0x007AFF, success: seed, warning: seed, danger: seed)
        #expect(Theme(brand: brand).contrastFailures().isEmpty)
    }

    @Test("An accent that already carries white text is kept exactly", arguments: [
        0x0050A0, 0x8B0000, 0x1B5E20, 0x6B4FD8
    ] as [SRGBColor])
    func keepsAReadableAccent(accent: SRGBColor) throws {
        try #require(accent.contrastRatio(with: .white) >= 4.5 + PaletteGenerator.margin)
        let light = Theme(brand: Brand(accent: accent)).palette(for: .light)
        #expect(light.accent.fill == accent)
        #expect(light.accent.onFill == .white)
    }

    @Test("A mid-tone accent is darkened only as far as white text needs")
    func darkensTheSystemBlue() {
        let fill = Theme.standard.palette(for: .light).accent.fill
        let ratio = fill.contrastRatio(with: .white)
        #expect(ratio >= 4.5)
        #expect(ratio < 4.8)
        #expect(AccentSweep.hueDistance(OKLCH(fill).hue, OKLCH(Brand.standard.accent).hue) < 0.05)
    }

    @Test("A bright accent keeps its brightness and carries dark content", arguments: [
        0xFFD60A, 0x84CC16, 0xFF9500, 0x5AC8FA
    ] as [SRGBColor])
    func keepsABrightAccent(accent: SRGBColor) throws {
        try #require(accent.contrastRatio(with: .white) < PaletteGenerator.lightSeedThreshold)
        let light = Theme(brand: Brand(accent: accent)).palette(for: .light)
        #expect(light.accent.fill == accent)
        #expect(light.accent.onFill.relativeLuminance < 0.05)
        #expect(light.accent.onFill.contrastRatio(with: light.accent.fill) >= 4.5)
    }

    @Test("A near-white or grey accent becomes a grey that stands out on white", arguments: [
        0xFFFFFF, 0xF2F2F2, 0xDDDDDD
    ] as [SRGBColor])
    func greyAccent(accent: SRGBColor) {
        let light = Theme(brand: Brand(accent: accent)).palette(for: .light)
        #expect(light.accent.onFill == .white)
        #expect(light.accent.fill.contrastRatio(with: light.background) >= 4.5)
    }

    @Test("In the dark, fills carry dark content and stand out from the background", arguments: AccentSweep.seeds)
    func darkFills(accent: SRGBColor) {
        for appearance in [Appearance.dark, Appearance(colorScheme: .dark, contrast: .increased)] {
            let palette = Theme(brand: Brand(accent: accent)).palette(for: appearance)
            for tone in Tone.allCases {
                let colors = palette[tone]
                #expect(colors.onFill.relativeLuminance < colors.fill.relativeLuminance, "\(tone) in \(appearance)")
                #expect(colors.fill.contrastRatio(with: palette.background) >= 3, "\(tone) in \(appearance)")
            }
        }
    }

    @Test("Increase Contrast reaches AAA for every text colour")
    func increasedContrastReachesAAA() {
        for colorScheme in [ColorScheme.light, .dark] {
            let palette = Theme.standard.palette(for: Appearance(colorScheme: colorScheme, contrast: .increased))
            let surfaces = [palette.background, palette.groupedBackground, palette.surface, palette.secondarySurface]
            for surface in surfaces + [palette.fill] {
                #expect(palette.secondaryText.contrastRatio(with: surface) >= 7)
                #expect(palette.accent.text.contrastRatio(with: surface) >= 7)
                #expect(palette.icon.contrastRatio(with: surface) >= 4.5)
            }
            #expect(palette.accent.onFill.contrastRatio(with: palette.accent.fill) >= 7)
        }
        let standard = Theme.standard.palette(for: .light)
        let increased = Theme.standard.palette(for: Appearance(colorScheme: .light, contrast: .increased))
        #expect(increased.secondaryText.relativeLuminance < standard.secondaryText.relativeLuminance)
    }

    @Test("Tinted surfaces carry the accent's hue; neutral ones don't depend on it")
    func tintedSurfaces() {
        let violet = SRGBColor(hex: 0x6B4FD8)
        let tinted = Theme(brand: Brand(accent: violet, tintsSurfaces: true))
        let neutral = Theme(brand: Brand(accent: violet))
        for appearance in [Appearance.light, .dark] {
            let surfaces = tinted.palette(for: appearance)
            #expect(surfaces.background != neutral.palette(for: appearance).background)
            for surface in [surfaces.background, surfaces.groupedBackground, surfaces.fill] {
                #expect(OKLCH(surface).chroma > 0.003, "\(surface) in \(appearance)")
            }
            let distance = AccentSweep.hueDistance(OKLCH(surfaces.fill).hue, OKLCH(violet).hue)
            #expect(distance < 0.3, "\(surfaces.fill) in \(appearance)")
            #expect(neutral.palette(for: appearance).background == Theme.standard.palette(for: appearance).background)
        }
    }

    @Test("A brand's own status colours are used")
    func customStatusColours() {
        let crimson = SRGBColor(hex: 0xB00020)
        let light = Theme(brand: Brand(accent: 0x007AFF, danger: crimson)).palette(for: .light)
        #expect(light.danger.fill == crimson)
        #expect(light.danger.onFill == .white)
    }

    @Test("Colourful tones keep their seed's hue", arguments: AccentSweep.seeds)
    func tonesKeepTheirHue(accent: SRGBColor) {
        let seed = OKLCH(accent)
        let palette = Theme(brand: Brand(accent: accent)).palette(for: .light)
        for color in [palette.accent.fill, palette.accent.text] where OKLCH(color).chroma > 0.06 && seed.chroma > 0.06 {
            #expect(AccentSweep.hueDistance(OKLCH(color).hue, seed.hue) < 0.15, "\(color) from \(accent)")
        }
    }

    @Test("The same brand always makes the same palettes")
    func deterministic() {
        let brand = Brand(accent: 0x1D7F8C, tintsSurfaces: true)
        for appearance in Appearance.allCases {
            #expect(Theme(brand: brand).palette(for: appearance) == Theme(brand: brand).palette(for: appearance))
        }
    }
}
