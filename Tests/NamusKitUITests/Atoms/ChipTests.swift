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
        #expect(ChipLook(isSelected: false, highlight: .accent).symbol("paintbrush") == "paintbrush")
    }

    @Test("VoiceOver hears a chip's symbol and title as one element, selected while it's selected, never a toggle")
    func titleAccessibility() {
        #expect(ChipLook(isSelected: false).titleAccessibility == ViewAccessibility(element: .combined))
        let selected = ViewAccessibility(element: .combined, traits: .isSelected)
        #expect(ChipLook(isSelected: true).titleAccessibility == selected)
        #expect(ChipLook(isSelected: false, highlight: .success).titleAccessibility.traits == [])
        #expect(!ChipLook(isSelected: true).titleAccessibility.isControl)
    }

    @Test("A chip toggle is read by its label, as a toggle, and as selected while it's on")
    func toggleAccessibility() {
        #expect(ViewAccessibility.toggle(isOn: false) == ViewAccessibility(traits: .isToggle))
        #expect(ViewAccessibility.toggle(isOn: true) == ViewAccessibility(traits: [.isToggle, .isSelected]))
    }

    /// A highlight was colour alone: with Differentiate Without Color on, a reaction a person gave looked like any
    /// other to someone who can't tell the tints apart.
    @Test(
        "With Differentiate Without Color, a highlighted chip is outlined in its tone, and without it isn't",
        arguments: ThemeFamily.allCases
    )
    func highlightWithoutColor(family: ThemeFamily) {
        let request = ChipLook(isSelected: false, highlight: .success).request
        let palette = family.theme.palette(for: .light)
        let marked = SurfaceLook(
            request,
            in: family.theme,
            appearance: .light,
            settings: AccessibilityPreferences(differentiatesWithoutColor: true)
        )
        #expect(marked.edge?.color == palette.success.text)
        #expect((marked.edge?.width ?? Theme.BorderWidth.none) >= .thin)
        let plain = SurfaceLook(ChipLook(isSelected: false).request, in: family.theme, appearance: .light)
        #expect(plain.edge?.color != palette.success.text)
    }

    @Test("A highlight tints the chip without selecting it, and selection wins over it", arguments: Tone.allCases)
    func highlight(tone: Tone) {
        let highlighted = ChipLook(isSelected: false, highlight: tone).request
        #expect(highlighted.tone == tone)
        #expect(!highlighted.isSelected)
        let selected = ChipLook(isSelected: true, highlight: tone).request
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
        let highlighted = SurfaceLook(
            ChipLook(isSelected: false, highlight: .success).request,
            in: Theme.glass,
            appearance: .light
        )
        #expect(highlighted.fill == .color(palette.success.surface))
        #expect(highlighted.foreground == .palette(palette.success.text))
    }

    @Test("Selected, highlighted or neither, a chip's words read on its surface", arguments: Appearance.allCases)
    func wordsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        let looks = [ChipLook(isSelected: false), ChipLook(isSelected: true)]
            + Tone.allCases.map { ChipLook(isSelected: false, highlight: $0) }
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
}
