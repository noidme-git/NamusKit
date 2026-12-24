import NamusKitUITesting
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

    @Test("A duration is read in seconds, with any fraction, never below 0", arguments: [
        (Duration.seconds(2), 2.0), (.milliseconds(1_500), 1.5), (.milliseconds(12_500), 12.5), (.zero, 0.0),
        (.seconds(-1), 0.0)
    ])
    func seconds(duration: Duration, seconds: Double) {
        #expect(abs(TokenSafety.seconds(duration) - seconds) < 1e-9)
    }

    @Test("A player's step is its tokens' interval in whole seconds: five where none is given, and never below one")
    func skipSeconds() {
        #expect(TokenSafety.skipSeconds(nil) == 5)
        #expect(TokenSafety.skipSeconds(.seconds(10)) == 10)
        #expect(TokenSafety.skipSeconds(.milliseconds(2_600)) == 3)
        #expect(TokenSafety.skipSeconds(.zero) == 1)
        #expect(TokenSafety.skipSeconds(.seconds(-4)) == 1)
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

    /// Each component was named in four places, the overriding and the naming among them, and a component left out
    /// of one was neither merged nor logged, with nothing to say so.
    @Test("Every component's tokens are registered once, by their property's name, in the order they're declared")
    func registry() {
        let declared = Mirror(reflecting: Theme.Components()).children.map { child in
            (label: child.label ?? "", type: type(of: child.value))
        }
        #expect(declared.count > 0)
        #expect(Theme.Components.registry.map(\.name) == declared.map(\.label))
        // Each component's tokens are a type of their own, so the type a key path reads names the one property it is.
        #expect(Set(declared.map { ObjectIdentifier($0.type) }).count == declared.count)
        for (entry, property) in zip(Theme.Components.registry, declared) {
            #expect(type(of: entry.tokens).valueType == property.type, "\(entry.name) is paired with its own tokens")
        }
    }

    @Test("A registered component merges its own tokens and no other's, and is named where they differ")
    func registeredMerging() {
        let theme = Theme.Components(chip: ChipTokens(spacing: 2), filterBar: FilterBarTokens(padding: 3))
        let part = Theme.Components(chip: ChipTokens(shape: .roundedRectangle))
        let merged = theme.overridden(by: part)
        #expect(merged.chip == ChipTokens(spacing: 2, shape: .roundedRectangle))
        #expect(merged.filterBar == FilterBarTokens(padding: 3))
        #expect(merged.names(differingFrom: theme) == ["chip"])
        #expect(merged.names(differingFrom: Theme.Components()) == ["chip", "filterBar"])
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

    @Test("A theme installed below a part of the app's overrides takes them over its own components")
    func themeBelowOverrides() {
        var environment = EnvironmentValues()
        #expect(environment.resolvedTheme.components == Theme.glass.components)
        environment.componentOverrides = Theme.Components(chip: ChipTokens(spacing: 12))
        environment.theme = Theme(components: Theme.Components(chip: ChipTokens(shape: .roundedRectangle)))
        #expect(environment.resolvedTheme.components.chip == ChipTokens(spacing: 12, shape: .roundedRectangle))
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

    // MARK: - Sizes the density leaves alone

    @Test("A watermark's, a step marker's and a track's tokens merge value by value, and are named where they differ")
    func densityFreeTokens() {
        let theme = Theme.Components(
            watermark: WatermarkTokens(opacity: 0.3),
            stepMarker: StepMarkerTokens(diameter: 28),
            filledTrack: FilledTrackTokens(thickness: 6)
        )
        let part = Theme.Components(
            watermark: WatermarkTokens(edgeBlur: 2),
            filledTrack: FilledTrackTokens(thickness: 8)
        )
        let merged = theme.overridden(by: part)
        #expect(merged.watermark == WatermarkTokens(opacity: 0.3, edgeBlur: 2))
        #expect(merged.stepMarker == StepMarkerTokens(diameter: 28))
        #expect(merged.filledTrack == FilledTrackTokens(thickness: 8))
        #expect(merged.names(differingFrom: theme) == ["watermark", "filledTrack"])
        #expect(theme.overriddenNames == ["watermark", "stepMarker", "filledTrack"])
    }

    @Test("A range slider's dragging scale merges with its other values, the nearer layer's winning")
    func draggingScaleMerges() {
        let theme = RangeSliderTokens(tone: .success, draggingScale: 1.2)
        #expect(theme.overridden(by: RangeSliderTokens(draggingScale: 1.3)) == RangeSliderTokens(
            tone: .success,
            draggingScale: 1.3
        ))
        #expect(theme.overridden(by: RangeSliderTokens(showsValues: false)).draggingScale == 1.2)
    }

    @Test("A badge's least side merges with its change scale, the nearer layer's winning, named where it differs")
    func badgeSideMerges() {
        let theme = Theme.Components(badge: BadgeTokens(minimumSide: 20, changeScale: 1.2))
        let merged = theme.overridden(by: Theme.Components(badge: BadgeTokens(minimumSide: 24)))
        #expect(merged.badge == BadgeTokens(minimumSide: 24, changeScale: 1.2))
        #expect(theme.badge.overridden(by: BadgeTokens(changeScale: 1.3)) == BadgeTokens(
            minimumSide: 20,
            changeScale: 1.3
        ))
        #expect(merged.names(differingFrom: theme) == ["badge"])
        #expect(Theme.Components(badge: BadgeTokens(minimumSide: 24)).overriddenNames == ["badge"])
    }

    /// A shutter button's tokens worked out its width from the ring renderer's metrics: a tokens type, beneath the
    /// atoms, used one.
    @Test("No tokens type works out its component's layout: none reaches for a component's or an atom's own maths")
    func tokensUseNoComponent() throws {
        let folder = KitSources.root.appending(path: "Atoms/Theme/Components")
        // Simple word boundaries: Unicode's join "Kit.RingMetrics" into one word.
        let maths = /\b[A-Z][A-Za-z]*(?:Metrics|Look)\./.wordBoundaryKind(.simple)
        for file in try KitSources.files(withExtension: "swift", in: folder) {
            for line in KitSources.code(of: file.text).split(separator: "\n") where line.contains(maths) {
                Issue.record("\(file.path): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}
