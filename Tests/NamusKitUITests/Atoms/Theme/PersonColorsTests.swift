import Testing
@testable import NamusKitUI

struct PersonColorsTests {
    /// FNV-1a 64-bit values, worked out independently: "" is the offset basis 0xCBF29CE484222325.
    @Test("A seed's hue is FNV-1a modulo 360, the same on every device", arguments: [
        ("", 77), ("a", 196), ("Ada Lovelace", 166), ("user-42", 99)
    ] as [(String, Int)])
    func knownHues(seed: String, hue: Int) {
        #expect(PersonHue.degrees(for: seed) == hue)
    }

    @Test("Seeds spread across the colour wheel")
    func huesSpread() {
        let hues = Set((0..<1000).map { PersonHue.degrees(for: "user-\($0)") })
        #expect(hues.count > 300)
        #expect(hues.allSatisfy { $0 >= 0 && $0 < 360 })
    }

    /// Avatars ignored the theme: in the high-contrast family their initials read only at AA.
    @Test(
        "A person's text reads on their surface at the theme's text contrast, at every hue",
        arguments: ThemeFamily.allCases, Appearance.allCases
    )
    func textReads(family: ThemeFamily, appearance: Appearance) {
        let theme = family.theme
        let requirement: ContrastRequirement = appearance.isIncreasedContrast || family == .highContrast
            ? .enhancedText
            : .text
        for hue in stride(from: 0, to: 360, by: 5) {
            let colors = theme.personColors(hue: hue, in: appearance)
            let ratio = colors.text.contrastRatio(with: colors.surface)
            #expect(requirement.isMet(by: ratio), "\(family), hue \(hue): \(ratio)")
        }
    }

    @Test("Dark surfaces are darker than light ones, and the text takes the surface's hue")
    func surfacesFollowTheAppearance() {
        for hue in stride(from: 0, to: 360, by: 30) {
            let light = Theme.glass.personColors(hue: hue, in: .light)
            let dark = Theme.glass.personColors(hue: hue, in: .dark)
            #expect(dark.surface.relativeLuminance < light.surface.relativeLuminance)
            let distance = AccentSweep.hueDistance(OKLCH(light.text).hue, OKLCH(light.surface).hue)
            #expect(distance < 0.35, "hue \(hue)")
        }
    }

    /// An avatar's body looks its colours up instead of searching for them each time it runs.
    @Test("The colours a theme keeps for a hue are the ones the search finds, in every appearance")
    func keptMatchesTheSearch() {
        for family in ThemeFamily.allCases {
            let theme = family.theme
            for hue in [0, 166, 359] {
                let kept = theme.personColors(hue: hue)
                for appearance in Appearance.allCases {
                    let searched = theme.personColors(hue: hue, in: appearance)
                    #expect(kept.surface.value(in: appearance) == searched.surface, "\(family), hue \(hue)")
                    #expect(kept.text.value(in: appearance) == searched.text, "\(family), hue \(hue)")
                }
                #expect(theme.personColors(hue: hue) == kept)
            }
        }
    }

    @Test("A hue outside the wheel is the same hue turned round it")
    func hueWraps() {
        #expect(Theme.glass.personColors(hue: 361) == Theme.glass.personColors(hue: 1))
        #expect(Theme.glass.personColors(hue: -1) == Theme.glass.personColors(hue: 359))
    }

    @Test("A seed's colours are the same every time")
    func stable() {
        let colors = Theme.glass.personColors(hue: PersonHue.degrees(for: "Ada Lovelace"), in: .light)
        #expect(colors == Theme.glass.personColors(hue: 166, in: .light))
    }
}
