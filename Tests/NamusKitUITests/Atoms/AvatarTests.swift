import SwiftUI
import Testing
@testable import NamusKitUI

struct AvatarTests {
    @Test("Initials are the first letters of the first two words, in upper case", arguments: [
        ("Ada Lovelace", "AL"),
        ("ada lovelace", "AL"),
        ("Ada", "A"),
        ("Ada Augusta King Lovelace", "AA"),
        ("  Ada   Lovelace  ", "AL"),
        ("jean-luc picard", "JL"),
        ("john.doe", "JD"),
        ("user_42", "U4"),
        ("(Ada) Lovelace", "AL"),
        ("123 Main Street", "1M"),
        ("Émile Zola", "ÉZ"),
        ("山田太郎", "山"),
        ("राम कुमार", "राकु"),
        ("😀 Party", "😀P"),
        ("👩‍💻 Team", "👩‍💻T")
    ])
    func initials(name: String, initials: String) {
        #expect(AvatarLook.initials(from: name) == initials)
    }

    @Test("A name without letters, digits or emoji has no initials", arguments: ["", "   ", "--", "(.)", "!!"])
    func noInitials(name: String) {
        #expect(AvatarLook.initials(from: name).isEmpty)
    }

    @Test("VoiceOver reads an avatar as one element, its name, as an image, never its initials")
    @MainActor
    func accessibility() {
        let named = AvatarLook.accessibility(name: "Ada Lovelace")
        #expect(named.label == .words(.given(Text(verbatim: "Ada Lovelace"))))
        #expect(named.element == .ignoringParts)
        #expect(named.traits == .isImage)
        #expect(!named.isHidden)
        #expect(!named.isControl)
    }

    @Test("An avatar without a name is decoration, which VoiceOver skips")
    func unnamedIsHidden() {
        #expect(AvatarLook.accessibility(name: "").isHidden)
    }

    @Test("The initials fill the circle without touching its edge, and shrink before they're cut")
    func initialsFit() {
        #expect(AvatarLook.initialsScale + 2 * AvatarLook.initialsInset < 1)
        #expect(AvatarLook.symbolScale < 1)
        #expect(AvatarLook.minimumInitialsScale > 0 && AvatarLook.minimumInitialsScale < 1)
    }

    /// FNV-1a 64-bit values, worked out independently: "" is the offset basis 0xCBF29CE484222325.
    @Test("A seed's hue is FNV-1a modulo 360, the same on every device", arguments: [
        ("", 77), ("a", 196), ("Ada Lovelace", 166), ("user-42", 99)
    ] as [(String, Int)])
    func knownHues(seed: String, hue: Int) {
        #expect(PersonColor.hue(for: seed) == hue)
    }

    @Test("Seeds spread across the colour wheel")
    func huesSpread() {
        let hues = Set((0..<1000).map { PersonColor.hue(for: "user-\($0)") })
        #expect(hues.count > 300)
        #expect(hues.allSatisfy { $0 >= 0 && $0 < 360 })
    }

    /// Avatars ignored the theme: in the high-contrast family their initials read only at AA.
    @Test(
        "Initials read on their circle at the theme's text contrast, at every hue",
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func initialsRead(family: Theme.Family, appearance: Appearance) {
        let theme = family.theme
        let requirement: ContrastRequirement = appearance.isIncreasedContrast || family == .highContrast
            ? .enhancedText
            : .text
        for hue in stride(from: 0, to: 360, by: 5) {
            let colors = theme.personColors(hue: hue, in: appearance)
            let ratio = colors.foreground.contrastRatio(with: colors.background)
            #expect(requirement.isMet(by: ratio), "\(family), hue \(hue): \(ratio)")
        }
    }

    @Test("Dark circles are darker than light ones, and initials take the circle's hue")
    func circlesFollowTheAppearance() {
        for hue in stride(from: 0, to: 360, by: 30) {
            let light = Theme.glass.personColors(hue: hue, in: .light)
            let dark = Theme.glass.personColors(hue: hue, in: .dark)
            #expect(dark.background.relativeLuminance < light.background.relativeLuminance)
            let distance = AccentSweep.hueDistance(OKLCH(light.foreground).hue, OKLCH(light.background).hue)
            #expect(distance < 0.35, "hue \(hue)")
        }
    }

    /// An avatar's body looks its colours up instead of searching for them each time it runs.
    @Test("The colours a theme keeps for a hue are the ones the search finds, in every appearance")
    func keptMatchesTheSearch() {
        for family in Theme.Family.allCases {
            let theme = family.theme
            for hue in [0, 166, 359] {
                let kept = theme.personColors(hue: hue)
                for appearance in Appearance.allCases {
                    #expect(kept[appearance] == theme.personColors(hue: hue, in: appearance), "\(family), hue \(hue)")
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

    @Test("An avatar's circle is the person's surface, and its initials the person's colour on it")
    func personColorsAgree() {
        let hue = PersonColor.hue(for: "Ada Lovelace")
        for family in Theme.Family.allCases {
            let theme = family.theme
            for appearance in Appearance.allCases {
                let colors = theme.personColors(hue: hue, in: appearance)
                #expect(colors.background == PersonColor.surface(hue: hue, in: appearance))
                let initials = PersonColor.color(
                    hue: hue,
                    on: [colors.background],
                    in: appearance,
                    reaching: theme.textContrast(in: appearance)
                )
                #expect(colors.foreground == initials, "\(family) in \(appearance)")
            }
        }
    }

    @Test("The sizes run from beside text to the top of a profile, and a custom diameter is fixed")
    func sizes() {
        let sizes: [Avatar.Size] = [.small, .medium, .large, .extraLarge]
        #expect(sizes.map { $0.diameter(density: .regular, textScale: 1) } == [28, 40, 56, 88])
        #expect(Avatar.Size.custom(diameter: 72).diameter(density: .compact, textScale: 3) == 72)
        #expect(Avatar.Size.custom(diameter: -4).diameter(density: .regular, textScale: 1) == 0)
    }

    @Test("A named size is its own; a custom diameter goes by the nearest named size, between them as well")
    func named() {
        for size in [Avatar.Size.small, .medium, .large, .extraLarge] {
            #expect(size.named == size)
        }
        #expect(Avatar.Size.custom(diameter: 20).named == .small, "below the smallest")
        #expect(Avatar.Size.custom(diameter: 33).named == .small, "nearer 28 than 40")
        #expect(Avatar.Size.custom(diameter: 35).named == .medium, "nearer 40 than 28")
        #expect(Avatar.Size.custom(diameter: 47).named == .medium, "nearer 40 than 56")
        #expect(Avatar.Size.custom(diameter: 49).named == .large, "nearer 56 than 40")
        #expect(Avatar.Size.custom(diameter: 71).named == .large, "nearer 56 than 88")
        #expect(Avatar.Size.custom(diameter: 73).named == .extraLarge, "nearer 88 than 56")
        #expect(Avatar.Size.custom(diameter: 200).named == .extraLarge, "above the largest")
        #expect(Avatar.Size.custom(diameter: -4).named == .small, "a negative diameter draws as nothing")
    }

    @Test("A named size follows the density, and grows with the text up to half as large again")
    func sizesFollowDensityAndText() {
        #expect(Avatar.Size.medium.diameter(density: .compact, textScale: 1) == 30)
        #expect(Avatar.Size.medium.diameter(density: .comfortable, textScale: 1) == 50)
        #expect(Avatar.Size.medium.diameter(density: .regular, textScale: 1.2) == 48)
        #expect(Avatar.Size.medium.diameter(density: .regular, textScale: 3) == 60)
        #expect(Avatar.Size.medium.diameter(density: .regular, textScale: 0.8) == 40)
    }
}
