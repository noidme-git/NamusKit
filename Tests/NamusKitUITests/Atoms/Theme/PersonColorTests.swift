import SwiftUI
import Testing
@testable import NamusKitUI

/// A person's colour: one hue for each seed, read as text on whatever surface it's drawn on, in every family.
struct PersonColorTests {
    static let roles: [SurfaceRole] = [.outgoingBubble, .incomingBubble, .card, .background, .bar]
    static let seeds = (0..<48).map { "person-\($0)" }

    @Test("A person's colour reads as text on the surface it's drawn on, in every family and appearance",
          arguments: ThemeFamily.allCases)
    func reads(family: ThemeFamily) {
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

    @Test("An avatar's initials are the person's colour on their circle")
    func avatarsAgree() {
        for appearance in Appearance.allCases {
            let hue = PersonColor.hue(for: "Ada Lovelace")
            let colors = AvatarColors(seed: "Ada Lovelace", appearance: appearance)
            #expect(colors.background == PersonColor.surface(hue: hue, in: appearance))
            #expect(colors.foreground == PersonColor.color(hue: hue, on: [colors.background], in: appearance))
        }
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
}
