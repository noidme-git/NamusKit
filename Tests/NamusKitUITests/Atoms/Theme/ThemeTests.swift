import SwiftUI
import Testing
@testable import NamusKitUI

struct ThemeTests {
    @Test("Themes made from equal brands are equal; from different brands they aren't")
    func equality() {
        let brand = Brand(accent: 0x6B4FD8, tintsSurfaces: true)
        #expect(Theme(brand: brand) == Theme(brand: brand))
        #expect(Theme(brand: brand) != Theme(brand: Brand(accent: 0x6B4FD8)))
        #expect(Theme() == Theme.glass)
    }

    /// Views that receive a palette again compare it with the last one: equal brands must give equal colours, or
    /// every view reading the theme would be drawn again.
    @Test("Two themes from one brand hand views equal colours")
    func equalColours() {
        let brand = Brand(accent: 0x84CC16)
        #expect(Theme(brand: brand).palette == Theme(brand: brand).palette)
        #expect(Theme(brand: brand).palette != Theme.glass.palette)
    }

    @Test("A theme gives back its brand's typography")
    func typography() {
        let brand = Brand(accent: 0x84CC16, typography: Typography(design: .rounded))
        #expect(Theme(brand: brand).typography == brand.typography)
    }

    @Test("A theme made by hand draws exactly the palettes it was given")
    func handMadePalettes() {
        let generated = Theme(brand: Brand(accent: 0x84CC16))
        let theme = Theme(typography: Typography(design: .serif)) { appearance in
            var palette = generated.palette(for: appearance)
            palette.groupedBackground = appearance.colorScheme == .dark ? 0x121214 : 0xF4F2EE
            return palette
        }
        for appearance in Appearance.allCases {
            var expected = generated.palette(for: appearance)
            expected.groupedBackground = appearance.colorScheme == .dark ? 0x121214 : 0xF4F2EE
            #expect(theme.palette(for: appearance) == expected)
        }
        #expect(theme.typography.design == .serif)
        var environment = EnvironmentValues()
        environment.colorScheme = .dark
        let resolved = theme.palette.groupedBackground.resolve(in: environment)
        #expect(abs(resolved.red - Float(0x12) / 255) < 0.002)
    }

    /// The environment compares a theme it receives again with the last one; a theme made by hand must compare by
    /// what it draws, so a changed colour reaches the views and an unchanged one doesn't redraw them.
    @Test("Themes are equal when they draw the same, however they were made")
    func equalByWhatTheyDraw() {
        let copy = Theme { Theme.glass.palette(for: $0) }
        #expect(copy == Theme.glass)
        let changed = Theme { appearance in
            var palette = Theme.glass.palette(for: appearance)
            palette.accent.text = palette.primaryText
            return palette
        }
        #expect(changed != Theme.glass)
        #expect(Theme(typography: Typography(design: .rounded)) { Theme.glass.palette(for: $0) } != Theme.glass)
    }

    /// A theme carried every component's tokens inline, about 4 KB copied with each theme, and the resolved theme a
    /// view reads carried two sets of them, merged again on every read of its components in a view's body.
    @Test("A theme and the resolved theme views read keep their component tokens behind a reference, so copy cheaply")
    func componentsCopyCheaply() {
        let tokens = MemoryLayout<Theme.Components>.size
        #expect(MemoryLayout<Theme>.size < tokens)
        #expect(MemoryLayout<ResolvedTheme>.size < tokens)
    }

    @Test("A hand-made palette that doesn't read is reported in the appearance it fails in")
    func handMadeFailures() {
        let theme = Theme { appearance in
            var palette = Theme.glass.palette(for: appearance)
            if appearance == .dark {
                palette.secondaryText = palette.surface
            }
            return palette
        }
        let failures = theme.contrastFailures()
        #expect(failures.isEmpty == false)
        #expect(failures.allSatisfy { $0.appearance == .dark && $0.foregroundRole == "secondaryText" })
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
        let palettes = Appearance.allCases.map { Theme.glass.palette(for: $0) }
        #expect(Set(palettes).count == 4)
    }

    @Test("The theme's colours resolve to each colour scheme's palette", arguments: [ColorScheme.light, .dark])
    func adaptiveColours(colorScheme: ColorScheme) {
        let theme = Theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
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

    @Test("The environment's theme is the glass one until a theme is installed")
    func environmentDefault() {
        #expect(EnvironmentValues().theme == Theme.glass)
    }

    @Test("The appearances are light and dark, each at standard and increased contrast")
    func appearances() {
        #expect(Appearance.allCases.count == 4)
        #expect(Set(Appearance.allCases).count == 4)
        #expect(Appearance.light.description == "light")
        #expect(Appearance(colorScheme: .dark, contrast: .increased).description == "dark, increased contrast")
    }
}
