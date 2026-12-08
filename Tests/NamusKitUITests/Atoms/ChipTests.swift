import Testing
@testable import NamusKitUI

struct ChipTests {
    /// The selected chip's surface read 1.08:1 (light) and 1.02:1 (dark) against an unselected one: colour alone, which
    /// WCAG 1.4.1 rules out. The checkmark is the cue that isn't colour.
    @Test("A selected chip leads with a checkmark, in place of its own symbol")
    func selectionSymbol() {
        #expect(ChipLook.symbol(nil, isSelected: false) == nil)
        #expect(ChipLook.symbol("paintbrush", isSelected: false) == "paintbrush")
        #expect(ChipLook.symbol(nil, isSelected: true) == "checkmark")
        #expect(ChipLook.symbol("paintbrush", isSelected: true) == "checkmark")
    }

    @Test("A chip is the accent's surface and text while selected, else the neutral fill and text")
    func colours() {
        let palette = Theme.standard.palette(for: .light)
        let selected = ChipLook.colors(isSelected: true, in: palette)
        #expect(selected.fill == palette.accent.surface)
        #expect(selected.content == palette.accent.text)
        let unselected = ChipLook.colors(isSelected: false, in: palette)
        #expect(unselected.fill == palette.fill)
        #expect(unselected.content == palette.primaryText)
    }

    @Test("Selected or not, a chip's words read on its capsule", arguments: Appearance.allCases)
    func wordsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for brand in [Brand.standard, Brand(accent: 0xFFD60A, tintsSurfaces: true)] {
            let palette = Theme(brand: brand).palette(for: appearance)
            for isSelected in [false, true] {
                let colors = ChipLook.colors(isSelected: isSelected, in: palette)
                let ratio = colors.content.contrastRatio(with: colors.fill)
                #expect(requirement.isMet(by: ratio), "\(brand.accent), selected: \(isSelected): \(ratio)")
            }
        }
    }
}
