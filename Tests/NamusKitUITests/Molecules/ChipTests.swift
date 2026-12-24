import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct ChipTests {
    /// The selected chip's surface read 1.08:1 (light) and 1.02:1 (dark) against an unselected one: colour alone, which
    /// WCAG 1.4.1 rules out. The checkmark is the cue that isn't colour.
    @Test("A selected chip leads with a checkmark, in place of its own symbol")
    func selectionSymbol() {
        #expect(ChipLook(isSelected: false).symbol(nil) == nil)
        #expect(ChipLook(isSelected: false).symbol("paintbrush") == "paintbrush")
        #expect(ChipLook(isSelected: true).symbol(nil) == "checkmark")
        #expect(ChipLook(isSelected: true).symbol("paintbrush") == "checkmark")
        #expect(ChipLook(isSelected: false, tone: .accent).symbol("paintbrush") == "paintbrush")
    }

    @Test("VoiceOver hears a chip's symbol and title as one element, selected while it's selected, never a toggle")
    func titleAccessibility() {
        #expect(ChipLook(isSelected: false).titleAccessibility == ViewAccessibility(element: .combined))
        let selected = ViewAccessibility(element: .combined, traits: .isSelected)
        #expect(ChipLook(isSelected: true).titleAccessibility == selected)
        #expect(ChipLook(isSelected: false, tone: .success).titleAccessibility.traits == [])
        #expect(!ChipLook(isSelected: true).titleAccessibility.isControl)
    }

    @Test("A chip given words for its title reads them in place of the title's own; without, it keeps its own")
    @MainActor
    func titleReading() {
        let words = ViewAccessibility.Words.given(Text(verbatim: "Price, From 500 to 2,000"))
        let read = ChipLook(isSelected: false).titleAccessibility(reading: words)
        #expect(read == ViewAccessibility(element: .combined, label: .words(words)))
        #expect(ChipLook(isSelected: true).titleAccessibility(reading: words).traits == .isSelected)
        let plain = ChipLook(isSelected: false)
        #expect(plain.titleAccessibility(reading: nil) == plain.titleAccessibility)
        var chip = Chip(Text(verbatim: "₹500 – ₹2,000"))
        chip.titleReading = words
        let applied = AppliedAccessibilityReading.values(in: chip)
        #expect(applied.contains(read), "the chip as drawn reads the words given")
        #expect(!applied.contains(ChipLook(isSelected: false).titleAccessibility))
    }

    @Test("A chip toggle is read by its label, as a toggle, and as selected while it's on")
    func toggleAccessibility() {
        #expect(ChipToggle.accessibility(isOn: false) == ViewAccessibility(traits: .isToggle))
        #expect(ChipToggle.accessibility(isOn: true) == ViewAccessibility(traits: [.isToggle, .isSelected]))
    }

    /// The toggle's traits and tap area were values the tests built, so a chip toggle that stopped applying them
    /// failed nothing.
    @Test("A chip toggle, as drawn, is a toggle selected while it's on, and its chip takes taps over the minimum area",
          arguments: [false, true])
    @MainActor
    func drawnToggle(isOn: Bool) {
        let toggle = Toggle(isOn: .constant(isOn)) { Text(verbatim: "Unread") }
            .toggleStyle(.chip)
        let applied = AppliedAccessibilityReading.values(in: toggle)
        #expect(applied.contains(ChipToggle.accessibility(isOn: isOn)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
    }

    /// The haptic played on every change of the toggle's value, so a filter the app turned on, as a saved search
    /// loaded, buzzed with no touch (decision 7). Its own tap, and VoiceOver's activation of it, press the button,
    /// which no drawing off screen can.
    @Test("A change the app makes to a chip toggle's value plays no haptic")
    @MainActor
    func toggleAppChangePlaysNothing() {
        func unread(_ isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: "Unread") }
                .toggleStyle(.chip)
        }
        let drawn = DrawnAccessibility(unread(false))
        #expect(drawn.appliedHaptics == [.selection])
        drawn.show(unread(true))
        drawn.show(unread(false))
        #expect(drawn.playedHaptics.isEmpty, "the app turned it on, then off: nothing a person did")
    }

    /// A chip's tone was colour alone: with Differentiate Without Color on, a reaction a person gave looked like any
    /// other to someone who can't tell the tints apart. Without the setting, a chip looks as it always has, even in
    /// the families that outline selection.
    @Test(
        "With Differentiate Without Color, a chip in a tone is outlined in it, and without it isn't, in every family",
        arguments: Theme.Family.allCases
    )
    func toneWithoutColor(family: Theme.Family) {
        let request = ChipLook(isSelected: false, tone: .success).request
        let palette = family.theme.palette(for: .light)
        let marked = SurfaceLook(
            request,
            in: family.theme,
            appearance: .light,
            settings: AccessibilityPreferences(differentiatesWithoutColor: true)
        )
        #expect(marked.edge?.color == palette.success.text)
        #expect((marked.edge?.width ?? Theme.BorderWidth.none) >= .thin)
        let plain = SurfaceLook(request, in: family.theme, appearance: .light)
        #expect(plain.edge?.color != palette.success.text)
        let untoned = SurfaceLook(ChipLook(isSelected: false).request, in: family.theme, appearance: .light)
        #expect(plain.edge == untoned.edge)
    }

    @Test("A tone colours the chip without selecting it, and selection wins over it", arguments: Tone.allCases)
    func tone(tone: Tone) {
        let toned = ChipLook(isSelected: false, tone: tone).request
        #expect(toned.tone == tone)
        #expect(!toned.isSelected)
        let selected = ChipLook(isSelected: true, tone: tone).request
        #expect(selected.tone == .accent)
        #expect(selected.isSelected)
    }

    @Test("A glass theme's chip is the accent's surface and text while selected, else the neutral fill and text")
    func colours() {
        let palette = Theme.glass.palette(for: .light)
        let selected = SurfaceLook(ChipLook(isSelected: true).request, in: Theme.glass, appearance: .light)
        #expect(selected.fill == .color(palette.accent.surface))
        #expect(selected.foreground == .palette(palette.accent.text))
        let unselected = SurfaceLook(ChipLook(isSelected: false).request, in: Theme.glass, appearance: .light)
        #expect(unselected.fill == .color(palette.fill))
        #expect(unselected.foreground == .palette(palette.primaryText))
        let toned = SurfaceLook(
            ChipLook(isSelected: false, tone: .success).request,
            in: Theme.glass,
            appearance: .light
        )
        #expect(toned.fill == .color(palette.success.surface))
        #expect(toned.foreground == .palette(palette.success.text))
    }

    @Test("Selected, in a tone or neither, a chip's words read on its surface", arguments: Appearance.allCases)
    func wordsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        let looks = [ChipLook(isSelected: false), ChipLook(isSelected: true)]
            + Tone.allCases.map { ChipLook(isSelected: false, tone: $0) }
        for brand in [Brand.standard, Brand(accent: 0xFFD60A, tintsSurfaces: true)] {
            let theme = Theme(brand: brand)
            for look in looks {
                let surface = SurfaceLook(look.request, in: theme, appearance: appearance)
                guard case .color(let fill)? = surface.fill, case .palette(let content) = surface.foreground else {
                    Issue.record("A chip on a solid surface draws a fill and a palette colour")
                    continue
                }
                let ratio = content.contrastRatio(with: fill)
                #expect(requirement.isMet(by: ratio), "\(brand.accent), \(look): \(ratio)")
            }
        }
    }

    /// The chip toggle's ring was in the small controls' corners, whatever the chip's own shape.
    @Test(
        "A chip toggle's ring follows the chip's shape, from the theme or its tokens",
        arguments: [nil, Theme.ControlShape.capsule, .roundedRectangle]
    )
    @MainActor
    func chipRing(shape: Theme.ControlShape?) {
        for family in Theme.Family.allCases {
            var theme = family.theme
            theme.components = Theme.Components(chip: ChipTokens(shape: shape))
            let resolved = ResolvedTheme(theme: theme, settings: .standard)
            let chip = ChipMetrics(resolved.components.chip, in: resolved)
            #expect(ChipToggle.focusShape(in: resolved) == chip.shape)
        }
    }

    @Test("A selected chip leads with the selection checkmark, so its state shows by more than colour")
    func selectionShowsBeyondColour() {
        #expect(ChipLook(isSelected: true).symbol(nil) == ChipLook.selectionSymbol)
    }

    @Test("Without overrides a chip draws as the theme does: small padding, extra-small spacing, a tag's title",
          arguments: Theme.Family.allCases, Theme.Density.allCases)
    func chipStandard(family: Theme.Family, density: Theme.Density) {
        var theme = family.theme
        theme.density = density
        let resolved = ComponentTokensTests.resolved(theme)
        let metrics = ChipMetrics(resolved.components.chip, in: resolved)
        #expect(metrics.padding == resolved.sizes.controlPadding(.small))
        #expect(metrics.spacing == resolved.spacing.xSmall)
        #expect(metrics.text == TextLook(.tag, coloring: .inherited))
        #expect(metrics.shape == resolved.corners.smallControl)
        #expect(ChipLook(isSelected: true).request == SurfaceRequest(role: .chip, isSelected: true))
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
        let reduced = ComponentTokensTests.resolved(
            .glass,
            settings: AccessibilityPreferences(reducesTransparency: true)
        )
        #expect(ComponentTokensTests.resolved().material(for: request) == .systemMaterial(.thin))
        #expect(reduced.material(for: request) == .solid(elevation: 0))
        // No edge asked for, but people act on a chip: Increase Contrast gives it at least a thin one.
        let increased = Appearance(colorScheme: .light, contrast: .increased)
        let edge = try #require(SurfaceLook(request, in: .glass, appearance: increased).edge)
        #expect(edge.width >= .thin)
        let outlined = try #require(SurfaceLook(request, in: .highContrast, appearance: .light).edge)
        #expect(outlined.width == .thick)
    }
}
