import SwiftUI
import Testing
@testable import NamusKitUI

/// Per-component overrides: the standard tokens come from the theme, the theme's overrides go over them, a part of
/// the app's go over those, value by value, and the kit's floors come last.
struct ComponentTokensTests {
    static func resolved(
        _ theme: Theme = .glass,
        settings: AccessibilityPreferences = .standard,
        overrides: Theme.Components = Theme.Components()
    ) -> ResolvedTheme {
        ResolvedTheme(theme: theme, settings: settings, overrides: overrides)
    }

    // MARK: - Chips

    @Test("Without overrides a chip draws as the theme does: small padding, extra-small spacing, a tag's title",
          arguments: Theme.Family.allCases, Theme.Density.allCases)
    func chipStandard(family: Theme.Family, density: Theme.Density) {
        var theme = family.theme
        theme.density = density
        let resolved = Self.resolved(theme)
        let metrics = ChipMetrics(resolved.components.chip, in: resolved)
        #expect(metrics.padding == resolved.sizes.controlPadding(.small))
        #expect(metrics.spacing == resolved.spacing.xSmall)
        #expect(metrics.text == TextLook(.tag, coloring: .inherited))
        #expect(metrics.shape == resolved.corners.smallControl)
        #expect(ChipLook(isSelected: true).request == SurfaceRequest(role: .chip, isSelected: true))
    }

    @Test("A chip's tokens change its padding, spacing, type and shape, sizes scaled by the density as the theme's are")
    func chipOverrides() {
        let tokens = ChipTokens(
            padding: Theme.ControlPadding(vertical: 4, horizontal: 10),
            spacing: 8,
            textRole: .label,
            textStyle: .footnote,
            shape: .roundedRectangle
        )
        let regular = Self.resolved(Theme(components: Theme.Components(chip: tokens)))
        let metrics = ChipMetrics(regular.components.chip, in: regular)
        #expect(metrics.padding == Theme.ControlPadding(vertical: 4, horizontal: 10))
        #expect(metrics.spacing == 8)
        #expect(metrics.text == TextLook(.label, textStyle: .footnote, coloring: .inherited))
        #expect(metrics.shape == .roundedRectangle(radius: Theme.Corners.rounded.small))
        let compact = Self.resolved(Theme(density: .compact, components: Theme.Components(chip: tokens)))
        let scaled = ChipMetrics(compact.components.chip, in: compact)
        #expect(scaled.padding == Theme.ControlPadding(vertical: 3, horizontal: 8))
        #expect(scaled.spacing == 6)
    }

    @Test("The theme's overrides go over the standard tokens, and a part of the app's over the theme's, value by value")
    func resolutionOrder() {
        let theme = Theme(components: Theme.Components(chip: ChipTokens(spacing: 2, shape: .roundedRectangle)))
        let resolved = Self.resolved(theme, overrides: Theme.Components(chip: ChipTokens(spacing: 12)))
        #expect(resolved.components.chip == ChipTokens(spacing: 12, shape: .roundedRectangle))
        let metrics = ChipMetrics(resolved.components.chip, in: resolved)
        #expect(metrics.spacing == 12)
        #expect(metrics.shape == .roundedRectangle(radius: theme.corners.small))
        #expect(metrics.padding == resolved.sizes.controlPadding(.small))
        // The nearest part of the app wins over one further up.
        let outer = Theme.Components(chip: ChipTokens(spacing: 4, selectedTone: .success))
        let inner = Theme.Components(chip: ChipTokens(spacing: 6))
        #expect(outer.overridden(by: inner).chip == ChipTokens(spacing: 6, selectedTone: .success))
    }

    @Test("A selected chip takes its tokens' tone, its edge in that tone where selection is outlined")
    func selectedTone() throws {
        let tokens = ChipTokens(selectedTone: .success)
        let palette = Theme.outlined.palette(for: .light)
        let look = SurfaceLook(ChipLook(isSelected: true, tokens: tokens).request, in: .outlined, appearance: .light)
        #expect(look.foreground == .palette(palette.success.text))
        #expect(try #require(look.edge).color == palette.success.text)
        let toned = ChipLook(isSelected: false, tone: .warning, tokens: tokens).request
        #expect(toned.tone == .warning)
    }

    @Test("A chip's material and edge replace its role's, and the accessibility floors still hold after them")
    func surfaceFloors() throws {
        let tokens = ChipTokens(material: .systemMaterial(.thin), border: Theme.BorderWidth.none)
        let request = ChipLook(isSelected: false, isInteractive: true, tokens: tokens).request
        let reduced = Self.resolved(.glass, settings: AccessibilityPreferences(reducesTransparency: true))
        #expect(Self.resolved().material(for: request) == .systemMaterial(.thin))
        #expect(reduced.material(for: request) == .solid(elevation: 0))
        // No edge asked for, but people act on a chip: Increase Contrast gives it at least a thin one.
        let increased = Appearance(colorScheme: .light, contrast: .increased)
        let edge = try #require(SurfaceLook(request, in: .glass, appearance: increased).edge)
        #expect(edge.width >= .thin)
        let outlined = try #require(SurfaceLook(request, in: .highContrast, appearance: .light).edge)
        #expect(outlined.width == .thick)
    }

    @Test("Lengths never go below zero and shares stay within 0 and 1")
    func floors() {
        let tokens = ChipTokens(padding: Theme.ControlPadding(vertical: -4, horizontal: 10), spacing: -3)
        let resolved = Self.resolved(Theme(components: Theme.Components(chip: tokens)))
        let metrics = ChipMetrics(resolved.components.chip, in: resolved)
        #expect(metrics.padding.vertical == 0 && metrics.padding.horizontal == 10)
        #expect(metrics.spacing == 0)
        #expect(TokenSafety.share(1.6) == 1 && TokenSafety.share(-1) == 0 && TokenSafety.share(.nan) == 1)
        #expect(TokenSafety.length(.nan) == 0)
    }

    // MARK: - Icon buttons

    @Test("An icon button's tokens change its widths, symbol and shape; the density and Dynamic Type still apply")
    func iconButtonOverrides() throws {
        let tokens = IconButtonTokens(
            diameters: [.small: 32, .regular: 40],
            symbolScale: 0.5,
            textRole: .tag,
            shape: .roundedRectangle
        )
        let theme = Theme(components: Theme.Components(iconButton: tokens))
        let regular = Self.resolved(theme)
        let metrics = IconButtonMetrics(regular.components.iconButton, size: .regular, in: regular, textScale: 1)
        #expect(metrics.diameter == 40)
        #expect(try #require(metrics.symbol.pointSize) == 20)
        #expect(metrics.symbol.role == .tag)
        #expect(metrics.shape == .roundedRectangle(radius: theme.corners.medium))
        let grown = IconButtonMetrics(regular.components.iconButton, size: .small, in: regular, textScale: 1.5)
        #expect(grown.diameter == 48)
        var compactTheme = theme
        compactTheme.density = .compact
        let compact = Self.resolved(compactTheme)
        let compactMetrics = IconButtonMetrics(compact.components.iconButton, size: .regular, in: compact, textScale: 1)
        #expect(compactMetrics.diameter == 30)
    }

    @Test("Without overrides an icon button is the theme's: its square-control shape and a symbol a little under half")
    func iconButtonStandard() {
        for family in Theme.Family.allCases {
            let resolved = Self.resolved(family.theme)
            let metrics = IconButtonMetrics(resolved.components.iconButton, size: .regular, in: resolved, textScale: 1)
            #expect(metrics.shape == resolved.corners.squareControl, "\(family)")
            let symbol = TextLook(.label, pointSize: (metrics.diameter * 0.45).rounded(), coloring: .inherited)
            #expect(metrics.symbol == symbol, "\(family)")
        }
        #expect(IconButtonTokens().diameters.isEmpty)
    }

    @Test("An icon button's tokens may set one control size: the others keep the theme's widths")
    func iconButtonOneSize() {
        let tokens = IconButtonTokens(diameters: [.small: 26])
        let resolved = Self.resolved(Theme(components: Theme.Components(iconButton: tokens)))
        func diameter(_ size: ControlSize) -> CGFloat {
            IconButtonMetrics(resolved.components.iconButton, size: size, in: resolved, textScale: 1).diameter
        }
        #expect(diameter(.small) == 26)
        #expect(diameter(.regular) == 36)
        #expect(diameter(.mini) == 24 && diameter(.large) == 44 && diameter(.extraLarge) == 52)
    }

    @Test("An icon button's symbol share is kept within 0 and 1, and its width at 2 points, on the 2-point grid")
    func iconButtonFloors() throws {
        let tokens = IconButtonTokens(diameters: [.regular: -10, .small: 0, .large: .nan, .mini: 5], symbolScale: 3)
        let resolved = Self.resolved(Theme(components: Theme.Components(iconButton: tokens)))
        func metrics(_ size: ControlSize) -> IconButtonMetrics {
            IconButtonMetrics(resolved.components.iconButton, size: size, in: resolved, textScale: 1)
        }
        #expect(metrics(.regular).diameter == 2)
        #expect(metrics(.small).diameter == 2)
        #expect(metrics(.large).diameter == 2)
        #expect(metrics(.mini).diameter == 6)
        #expect(try #require(metrics(.regular).symbol.pointSize) == 2)
    }

    @Test("Overrides merge per component and per value, and an override that changes nothing is equal to none")
    func merging() {
        let base = IconButtonTokens(diameters: [.small: 28, .regular: 40], shape: .capsule)
        let merged = base.overridden(by: IconButtonTokens(diameters: [.small: 32, .large: 48], symbolScale: 0.4))
        // Widths merge size by size: the nearer layer's sizes win, the others are kept, and unset sizes stay unset.
        #expect(merged.diameters == [.small: 32, .regular: 40, .large: 48])
        #expect(merged.shape == .capsule && merged.symbolScale == 0.4)
        #expect(base.overridden(by: IconButtonTokens()) == base)
        #expect(Theme.Components().overriddenNames.isEmpty)
        let both = Theme.Components(chip: ChipTokens(spacing: 2), bubble: BubbleTokens(drawsTail: false))
        #expect(both.overriddenNames == ["chip", "bubble"])
        // A change names each component whose tokens differ, one put back to none included.
        #expect(Theme.Components().names(differingFrom: both) == ["chip", "bubble"])
        #expect(both.names(differingFrom: Theme.Components(chip: ChipTokens(spacing: 2))) == ["bubble"])
    }

    // MARK: - From the environment

    @Test("The environment's resolved theme carries the theme's components with each part of the app's over them")
    func environmentResolution() {
        var environment = EnvironmentValues()
        environment.theme = Theme(components: Theme.Components(chip: ChipTokens(shape: .roundedRectangle)))
        environment.componentOverrides = Theme.Components(chip: ChipTokens(spacing: 12))
        #expect(environment.resolvedTheme.components.chip == ChipTokens(spacing: 12, shape: .roundedRectangle))
        // A nested part of the app goes over the one around it, as componentTokens(_:_:) layers them.
        environment.componentOverrides = environment.componentOverrides.overridden(
            by: Theme.Components(chip: ChipTokens(spacing: 6, selectedTone: .success))
        )
        let chip = environment.resolvedTheme.components.chip
        #expect(chip == ChipTokens(spacing: 6, shape: .roundedRectangle, selectedTone: .success))
    }

    @Test("A theme's components are part of it: two themes that differ only there are different")
    func partOfTheTheme() {
        let changed = Theme(components: Theme.Components(chip: ChipTokens(selectedTone: .warning)))
        #expect(changed != .glass)
        #expect(Theme(components: Theme.Components()) == .glass)
        for family in Theme.Family.allCases {
            #expect(family.theme.components == Theme.Components(), "\(family)")
        }
    }
}
