import SwiftUI
import Testing
@testable import NamusKitUI

/// How the theme applies each accessibility setting, once, for every view.
struct ResolvedThemeTests {
    static func resolved(_ theme: Theme, _ settings: AccessibilityPreferences) -> ResolvedTheme {
        ResolvedTheme(theme: theme, settings: settings)
    }

    @Test("With no setting on, the resolved theme is the theme as made", arguments: Theme.Family.allCases)
    func defaults(family: Theme.Family) {
        let theme = family.theme
        let resolved = Self.resolved(theme, .standard)
        #expect(resolved.borders == theme.borders)
        #expect(resolved.motion == theme.motion)
        #expect(resolved.density == theme.density)
        #expect(resolved.spacing == theme.spacing)
        #expect(resolved.stacksContent == false)
        for role in SurfaceRole.allCases {
            #expect(resolved.material(for: role) == theme.surfaces[role])
        }
    }

    @Test(
        "Increase Contrast gives everything people act on an edge, and outlines selection",
        arguments: Theme.Family.allCases
    )
    func increaseContrast(family: Theme.Family) {
        let borders = Self.resolved(family.theme, AccessibilityPreferences(contrast: .increased)).borders
        #expect(borders.interactive >= .thin)
        #expect(borders.outlinesSelection)
        for role in SurfaceRole.allCases where role.isInteractive {
            #expect(borders.width(for: role, isInteractive: false) >= .thin, "\(role)")
        }
        #expect(borders.width(for: .card, isInteractive: true) >= .thin)
    }

    @Test(
        "Button Shapes gives everything people act on an edge, and marks the controls drawn without a shape",
        arguments: Theme.Family.allCases
    )
    func buttonShapes(family: Theme.Family) {
        let theme = family.theme
        #expect(!Self.resolved(theme, .standard).borders.marksBorderlessControls)
        let borders = Self.resolved(theme, AccessibilityPreferences(showsButtonShapes: true)).borders
        #expect(borders.interactive >= .thin)
        #expect(borders.interactive >= theme.borders.interactive, "never thinner than the theme's own")
        #expect(borders.marksBorderlessControls)
        for role in SurfaceRole.allCases where role.isInteractive {
            #expect(borders.width(for: role, isInteractive: false) >= .thin, "\(role)")
        }
        #expect(borders.width(for: .card, isInteractive: true) >= .thin)
        #expect(borders.outlinesSelection == theme.borders.outlinesSelection, "only Increase Contrast outlines it")
    }

    @Test(
        "Text reads at AAA with Increase Contrast, or where the theme's palettes are made for it; else at AA",
        arguments: Theme.Family.allCases
    )
    func textContrast(family: Theme.Family) {
        let standard = Self.resolved(family.theme, .standard).textContrast
        #expect(standard == (family == .highContrast ? .enhancedText : .text))
        let increased = Self.resolved(family.theme, AccessibilityPreferences(contrast: .increased))
        #expect(increased.textContrast == .enhancedText)
    }

    @Test("A palette made by hand whose text reads at 7:1 everywhere counts as made for Increase Contrast")
    func textContrastOfPalettesMadeByHand() {
        let generated = Theme.glass
        let increased = Theme { appearance in
            generated.palette(for: Appearance(colorScheme: appearance.colorScheme, contrast: .increased))
        }
        #expect(increased.textContrast == .enhancedText)
        let mixed = Theme { appearance in
            appearance.isDark ? increased.palette(for: appearance) : generated.palette(for: appearance)
        }
        #expect(mixed.textContrast == .text)
    }

    /// The resolved theme restated the rule that text needs 7:1 with Increase Contrast beside its owner, so the scrim
    /// behind white words, which reads it, would have kept the old rule had the owner's changed.
    @Test(
        "Text needs 4.5:1, or 7:1 with Increase Contrast, by one rule the theme and the resolved theme both read",
        arguments: Theme.Family.allCases
    )
    func textContrastHasOneOwner(family: Theme.Family) {
        #expect(ContrastRequirement.text(at: .standard) == .text)
        #expect(ContrastRequirement.text(at: .increased) == .enhancedText)
        for appearance in Appearance.allCases {
            #expect(ContrastRequirement.text(in: appearance) == ContrastRequirement.text(at: appearance.contrast))
            let resolved = Self.resolved(family.theme, AccessibilityPreferences(contrast: appearance.contrast))
            #expect(resolved.textContrast == family.theme.textContrast(in: appearance), "\(family), \(appearance)")
        }
    }

    @Test("Increase Contrast turns clear glass regular, and gives a solid chip an edge")
    func increaseContrastSurfaces() {
        let increased = Appearance(colorScheme: .light, contrast: .increased)
        let overMedia = SurfaceLook(SurfaceRequest(role: .overlayOnMedia), in: Theme.glass, appearance: increased)
        #expect(overMedia.liquidGlass?.isClear == false)
        #expect(overMedia.dimming == 0)
        let chip = SurfaceLook(SurfaceRequest(role: .chip), in: Theme.glass, appearance: increased)
        #expect(chip.edge?.width == .thin)
        #expect(chip.edge?.color == Theme.glass.palette(for: increased).outline)
        let standardChip = SurfaceLook(SurfaceRequest(role: .chip), in: Theme.glass, appearance: .light)
        #expect(standardChip.edge == nil)
    }

    @Test(
        "Reduce Transparency turns glass and system materials solid, in every family",
        arguments: Theme.Family.allCases
    )
    func reduceTransparency(family: Theme.Family) {
        var theme = family.theme
        theme.surfaces[.sheet] = .systemMaterial(.thin)
        let settings = AccessibilityPreferences(reducesTransparency: true)
        #expect(Self.resolved(theme, settings).material(for: .sheet) == .solid(elevation: 0))
        for role in SurfaceRole.allCases {
            for appearance in Appearance.allCases {
                let request = SurfaceRequest(role: role)
                let look = SurfaceLook(request, in: theme, appearance: appearance, settings: settings)
                #expect(look.liquidGlass == nil, "\(family): \(role) in \(appearance)")
                #expect(look.dimming == 0)
                if case .material? = look.fill {
                    Issue.record("\(family): \(role) draws a material with Reduce Transparency")
                }
            }
        }
    }

    @Test("Glass turned solid keeps its tint", arguments: Tone.allCases)
    func reduceTransparencyKeepsTint(tone: Tone) {
        let settings = AccessibilityPreferences(reducesTransparency: true)
        let request = SurfaceRequest(role: .floatingControl, tint: tone, isInteractive: true)
        let look = SurfaceLook(request, in: Theme.glass, appearance: .dark, settings: settings)
        let palette = Theme.glass.palette(for: .dark)
        #expect(look.fill == .color(palette[tone].fill))
        #expect(look.foreground == .palette(palette[tone].onFill))
    }

    @Test("Reduce Motion reduces every family's motion", arguments: Theme.Family.allCases)
    func reduceMotion(family: Theme.Family) {
        let resolved = Self.resolved(family.theme, AccessibilityPreferences(reducesMotion: true))
        #expect(resolved.motion == .reduced)
        #expect(resolved.motion.fadesTransitions)
        #expect(resolved.motion.settlesPressedControls == false)
    }

    @Test(
        "Differentiate Without Color outlines selection, so it shows by more than colour",
        arguments: Theme.Family.allCases
    )
    func differentiateWithoutColor(family: Theme.Family) {
        let settings = AccessibilityPreferences(differentiatesWithoutColor: true)
        #expect(Self.resolved(family.theme, settings).borders.outlinesSelection)
        let request = SurfaceRequest(role: .chip, isSelected: true)
        let look = SurfaceLook(request, in: family.theme, appearance: .light, settings: settings)
        #expect(look.edge?.color == family.theme.palette(for: .light).accent.text)
        #expect((look.edge?.width ?? Theme.BorderWidth.none) >= .thin)
    }

    @Test("At accessibility text sizes, layouts stack and a compact density loosens", arguments: [
        (DynamicTypeSize.large, false), (.xxxLarge, false), (.accessibility1, true), (.accessibility5, true)
    ])
    func dynamicType(size: DynamicTypeSize, isAccessibilitySize: Bool) {
        var theme = Theme.glass
        theme.density = .compact
        let resolved = Self.resolved(theme, AccessibilityPreferences(dynamicTypeSize: size))
        #expect(resolved.stacksContent == isAccessibilitySize)
        #expect(resolved.density == (isAccessibilitySize ? .regular : .compact))
        var comfortable = Theme.glass
        comfortable.density = .comfortable
        #expect(Self.resolved(comfortable, AccessibilityPreferences(dynamicTypeSize: size)).density == .comfortable)
    }

    @Test("The settings are read from the environment")
    func readsTheEnvironment() {
        var environment = EnvironmentValues()
        environment.dynamicTypeSize = .accessibility2
        let settings = AccessibilityPreferences(environment)
        #expect(settings.dynamicTypeSize == .accessibility2)
        #expect(settings.usesAccessibilityTextSize)
        #expect(AccessibilityPreferences(EnvironmentValues()) == .standard)
        #expect(environment.resolvedTheme.theme == Theme.glass)
        #expect(environment.resolvedTheme.settings == settings)
    }
}

struct LabelLineLimitTests {
    @Test("A short label keeps to one line, and takes as many as it needs at accessibility text sizes", arguments: [
        (DynamicTypeSize.large, 1 as Int?), (.xxxLarge, 1), (.accessibility1, nil), (.accessibility5, nil)
    ])
    func lineLimit(size: DynamicTypeSize, limit: Int?) {
        let resolved = ResolvedTheme(theme: .glass, settings: AccessibilityPreferences(dynamicTypeSize: size))
        #expect(resolved.labelLineLimit == limit)
    }
}
