import SwiftUI
import Testing
@testable import NamusKitUI

/// A person's colour: one hue for each seed, read as text on whatever surface it's drawn on, in every family.
struct PersonColorTests {
    static let roles: [SurfaceRole] = [.outgoingBubble, .incomingBubble, .card, .background, .bar]
    static let seeds = (0..<48).map { "person-\($0)" }

    @Test("A person's colour reads as text on the surface it's drawn on, in every family and appearance",
          arguments: Theme.Family.allCases)
    func reads(family: Theme.Family) {
        for brand in [Brand.standard, Brand(accent: 0xFFD60A, tintsSurfaces: true)] {
            let theme = family.theme(brand: brand)
            for appearance in Appearance.allCases {
                let increased = appearance.isIncreasedContrast || family == .highContrast
                let needed: ContrastRequirement = increased ? .enhancedText : .text
                for role in Self.roles {
                    let backgrounds = BubbleSurfaceTests.backgrounds(role, theme: theme, appearance: appearance)
                    for seed in Self.seeds {
                        let colour = theme.personColor(seed: seed, on: role, in: appearance)
                        for background in backgrounds {
                            let ratio = colour.contrastRatio(with: background)
                            #expect(needed.isMet(by: ratio), "\(family) \(role) \(seed) in \(appearance): \(ratio)")
                        }
                    }
                }
            }
        }
    }

    @Test("A seed is always the same colour, keeps its hue on every surface, and seeds spread across hues")
    func stableAndSpread() {
        let theme = Theme.glass
        let first = theme.personColor(seed: "Ada", on: .incomingBubble, in: .light)
        #expect(first == theme.personColor(seed: "Ada", on: .incomingBubble, in: .light))
        let onOutgoing = theme.personColor(seed: "Ada", on: .outgoingBubble, in: .light)
        #expect(AccentSweep.hueDistance(OKLCH(first).hue, OKLCH(onOutgoing).hue) < 0.35)
        let colours = Set(Self.seeds.map { theme.personColor(seed: $0, on: .incomingBubble, in: .light) })
        #expect(colours.count > Self.seeds.count / 2)
    }

    @Test("The colour drawn follows the appearance, as the exact colour of each one", arguments: [
        ColorScheme.light, .dark
    ])
    func drawnFollowsTheAppearance(colorScheme: ColorScheme) {
        let theme = Theme.elevated(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        let resolved = ResolvedTheme(theme: theme, settings: .standard)
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        let drawn = resolved.personColor(seed: "Ada", on: .incomingBubble).resolve(in: environment)
        let exact = theme.personColor(seed: "Ada", on: .incomingBubble, in: Appearance(colorScheme: colorScheme))
        #expect(abs(drawn.red - Float(exact.red) / 255) < 0.002)
        #expect(abs(drawn.green - Float(exact.green) / 255) < 0.002)
        #expect(abs(drawn.blue - Float(exact.blue) / 255) < 0.002)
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
}
