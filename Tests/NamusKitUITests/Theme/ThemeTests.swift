import SwiftUI
import Testing
@testable import NamusKitUI

struct ThemeTests {
    @Test("Themes made from equal brands are equal; from different brands they aren't")
    func equality() {
        let brand = Brand(accent: 0x5B4BEB, tintsSurfaces: true)
        #expect(Theme(brand: brand) == Theme(brand: brand))
        #expect(Theme(brand: brand) != Theme(brand: Brand(accent: 0x5B4BEB)))
        #expect(Theme() == Theme.standard)
    }

    /// Views that receive a palette again compare it with the last one: equal brands must give equal colours, or
    /// every view reading the theme would be drawn again.
    @Test("Two themes from one brand hand views equal colours")
    func equalColours() {
        let brand = Brand(accent: 0x84CC16)
        #expect(Theme(brand: brand).palette == Theme(brand: brand).palette)
        #expect(Theme(brand: brand).palette != Theme.standard.palette)
    }

    @Test("A theme gives back its brand and its typography")
    func brandAndTypography() {
        let brand = Brand(accent: 0x84CC16, typography: Typography(design: .rounded))
        let theme = Theme(brand: brand)
        #expect(theme.brand == brand)
        #expect(theme.typography.design == .rounded)
    }

    /// iOS 26 and macOS 26 changed the system's colours: blue was #007AFF, orange #FF9500 and red #FF3B30.
    @Test("The standard brand is the system's blue, green, orange and red on neutral surfaces")
    func standardBrand() {
        let brand = Brand.standard
        #expect(brand.accent == 0x0088FF)
        #expect(brand.success == 0x34C759)
        #expect(brand.warning == 0xFF8D28)
        #expect(brand.danger == 0xFF383C)
        #expect(brand.tintsSurfaces == false)
        #expect(brand.typography == .standard)
    }

    @Test("Each appearance has its own palette")
    func palettesPerAppearance() {
        let palettes = Appearance.allCases.map { Theme.standard.palette(for: $0) }
        #expect(Set(palettes).count == 4)
    }

    @Test("The theme's colours resolve to each colour scheme's palette", arguments: [ColorScheme.light, .dark])
    func adaptiveColours(colorScheme: ColorScheme) {
        let theme = Theme(brand: Brand(accent: 0x5B4BEB, tintsSurfaces: true))
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        let expected = theme.palette(for: Appearance(colorScheme: colorScheme))
        let pairs: [(Color, SRGBColor)] = [
            (theme.palette.background, expected.background),
            (theme.palette.secondaryText, expected.secondaryText),
            (theme.palette.accent.fill, expected.accent.fill),
            (theme.palette.accent.onFill, expected.accent.onFill),
            (theme.palette.danger.text, expected.danger.text)
        ]
        for (color, srgb) in pairs {
            let resolved = color.resolve(in: environment)
            #expect(abs(resolved.red - Float(srgb.red) / 255) < 0.002, "\(srgb)")
            #expect(abs(resolved.green - Float(srgb.green) / 255) < 0.002, "\(srgb)")
            #expect(abs(resolved.blue - Float(srgb.blue) / 255) < 0.002, "\(srgb)")
        }
    }

    @Test("An adaptive colour holds one value for each appearance", arguments: Appearance.allCases)
    func adaptiveValues(appearance: Appearance) {
        let values = AppearanceValues { appearance -> SRGBColor in
            switch (appearance.colorScheme, appearance.contrast) {
            case (.light, .standard): 0x111111
            case (.dark, .standard): 0x222222
            case (.light, _): 0x333333
            default: 0x444444
            }
        }
        let color = AdaptiveColor(values: values)
        #expect(color.value(in: appearance) == values[appearance])
        #expect(Set(Appearance.allCases.map { color.value(in: $0) }).count == 4)
    }

    @Test("The environment's theme is the standard one until a theme is installed")
    func environmentDefault() {
        #expect(EnvironmentValues().theme == Theme.standard)
    }

    @Test("The appearances are light and dark, each at standard and increased contrast")
    func appearances() {
        #expect(Appearance.allCases.count == 4)
        #expect(Set(Appearance.allCases).count == 4)
        #expect(Appearance.light.description == "light")
        #expect(Appearance(colorScheme: .dark, contrast: .increased).description == "dark, increased contrast")
    }
}
