import SwiftUI
import Testing
@testable import NamusKitUI

struct ThemeFamilyTests {
    typealias SurfaceMaterial = Theme.SurfaceMaterial

    /// What each family draws for each role, in the order of `SurfaceRole.allCases`: background, card, field, chip,
    /// bar, floating control, sheet, menu, over media, outgoing bubble, incoming bubble.
    static let materials: [Theme.Family: [SurfaceMaterial]] = [
        .glass: [
            .solid(elevation: 0), .solid(elevation: 0), .solid(elevation: 0), .solid(elevation: 0),
            .glass(.regular), .glass(.regular), .solid(elevation: 0), .glass(.regular), .glass(.clear),
            .tinted(.accent), .solid(elevation: 0)
        ],
        .solid: Array(repeating: .solid(elevation: 0), count: 9) + [.tinted(.accent), .solid(elevation: 0)],
        .elevated: [
            .solid(elevation: 0), .solid(elevation: 1), .solid(elevation: 0), .solid(elevation: 0),
            .solid(elevation: 2), .solid(elevation: 3), .solid(elevation: 3), .solid(elevation: 4),
            .solid(elevation: 3), .tinted(.accent), .solid(elevation: 1)
        ],
        .outlined: [
            .solid(elevation: 0), .clear, .clear, .clear,
            .solid(elevation: 0), .solid(elevation: 0), .solid(elevation: 0), .solid(elevation: 0),
            .solid(elevation: 0), .clear, .clear
        ],
        .immersive: [
            .solid(elevation: 0), .solid(elevation: 0), .solid(elevation: 0), .solid(elevation: 0),
            .glass(.regular), .glass(.regular), .solid(elevation: 0), .glass(.regular), .glass(.clear),
            .tinted(.accent), .solid(elevation: 0)
        ],
        .highContrast: Array(repeating: .solid(elevation: 0), count: 9) + [.tinted(.accent), .solid(elevation: 0)]
    ]

    @Test("Each family maps every role to its material", arguments: Theme.Family.allCases)
    func roleMapping(family: Theme.Family) throws {
        let expected = try #require(Self.materials[family])
        #expect(SurfaceRole.allCases.map { family.theme.surfaces[$0] } == expected)
    }

    /// Apple keeps Liquid Glass to the functional layer; content drawn on glass confuses the hierarchy.
    @Test("No family puts glass on the content layer", arguments: Theme.Family.allCases)
    func glassOnlyFloats(family: Theme.Family) {
        for role in SurfaceRole.allCases where !role.isFloating {
            if case .glass = family.theme.surfaces[role] {
                Issue.record("\(family) draws \(role) on glass")
            }
        }
    }

    /// Clear glass keeps its label white over its dimming, which belongs over photos and video, not the app's content.
    @Test("Clear glass appears only over media, in every family", arguments: Theme.Family.allCases)
    func clearGlassOverMedia(family: Theme.Family) {
        for role in SurfaceRole.allCases {
            if case .glass(let glass) = family.theme.surfaces[role], glass.isClear {
                #expect(role == .overlayOnMedia, "\(family): \(role)")
            }
        }
    }

    @Test("Each family's other parts")
    func parts() {
        let glass = Theme.glass
        #expect(glass.corners == .rounded && glass.borders == .standard && glass.elevation == .flat)
        #expect(glass.density == .regular && glass.motion == .standard && glass.haptics == .standard)
        #expect(Theme.solid.corners == .sharp && Theme.solid.elevation == .flat)
        #expect(Theme.elevated.elevation == .raised && Theme.elevated.corners == .rounded)
        let outlined = Theme.outlined
        #expect(outlined.corners == .sharp && outlined.borders == .outlined)
        #expect(outlined.density == .comfortable && outlined.motion == .calm)
        #expect(Theme.immersive.corners == .round && Theme.immersive.motion == .expressive)
        let highContrast = Theme.highContrast
        #expect(highContrast.borders == .highContrast && highContrast.density == .comfortable)
        #expect(highContrast.motion == .reduced && highContrast.elevation == .flat)
    }

    @Test("Glass is the default: a theme from a brand is the glass family's", arguments: [
        Brand.standard, Brand(accent: 0x6B4FD8, tintsSurfaces: true)
    ])
    func glassIsTheDefault(brand: Brand) {
        #expect(Theme(brand: brand) == Theme.glass(brand: brand))
        #expect(Theme() == Theme.glass)
        #expect(EnvironmentValues().theme == Theme.glass)
    }

    @Test("Each family is made from a brand: its colours and type", arguments: Theme.Family.allCases)
    func madeFromABrand(family: Theme.Family) {
        let brand = Brand(accent: 0x6B4FD8, tintsSurfaces: true, typography: Typography(design: .rounded))
        let theme = family.theme(brand: brand)
        #expect(theme.typography == brand.typography)
        #expect(theme == family.theme(brand: brand))
        #expect(theme != family.theme)
        for appearance in Appearance.allCases {
            let generated = Theme(brand: brand).palette(for: appearance)
            if family == .highContrast {
                let increased = Appearance(colorScheme: appearance.colorScheme, contrast: .increased)
                #expect(theme.palette(for: appearance) == Theme(brand: brand).palette(for: increased))
            } else {
                #expect(theme.palette(for: appearance) == generated)
            }
        }
    }

    @Test("The families are six different themes")
    func distinct() {
        let themes = Theme.Family.allCases.map(\.theme)
        for (index, theme) in themes.enumerated() {
            for other in themes[(index + 1)...] {
                #expect(theme != other)
            }
        }
    }

    @Test("Every family's palette reads, for a sweep of brands", arguments: Theme.Family.allCases)
    func contrastHolds(family: Theme.Family) {
        for accent in AccentSweep.seeds.prefix(24) {
            for tintsSurfaces in [false, true] {
                let failures = family.theme(brand: Brand(accent: accent, tintsSurfaces: tintsSurfaces))
                    .contrastFailures()
                #expect(failures.isEmpty, "\(family), \(accent), tinted: \(tintsSurfaces): \(failures.prefix(3))")
            }
        }
    }

    /// The enhanced 7:1 contrast in every appearance, not only with Increase Contrast.
    @Test("High contrast reads at the enhanced ratio in light and dark alike", arguments: [Appearance.light, .dark])
    func highContrastIsEnhanced(appearance: Appearance) {
        let increased = Appearance(colorScheme: appearance.colorScheme, contrast: .increased)
        #expect(Theme.highContrast.palette(for: appearance).contrastFailures(in: increased).isEmpty)
        #expect(Theme.glass.palette(for: appearance).contrastFailures(in: increased).isEmpty == false)
    }

    @Test("An app's own theme takes any parts, and a part changed later changes the theme")
    func ownTheme() {
        var surfaces = Theme.Surfaces.glass
        surfaces[.card] = .solid(elevation: 1)
        let theme = Theme(brand: .standard, surfaces: surfaces, elevation: .raised, density: .compact)
        #expect(theme.surfaces[.card] == .solid(elevation: 1))
        #expect(theme.surfaces[.bar] == .glass(.regular))
        #expect(theme != Theme.glass)
        var changed = Theme.glass
        changed.density = .compact
        #expect(changed != Theme.glass)
        changed.density = .regular
        #expect(changed == Theme.glass)
        let handMade = Theme(corners: .round, motion: .calm) { Theme.glass.palette(for: $0) }
        #expect(handMade.corners == .round && handMade.motion == .calm)
        #expect(handMade != Theme.glass)
    }

    @Test("Borders keep a visible edge for focus and errors, whatever the theme asks")
    func emphasizedEdgeIsVisible() {
        var borders = Theme.Borders(emphasized: .none) { _ in .none }
        #expect(borders.emphasized == .thin)
        borders.emphasized = .hairline
        #expect(borders.emphasized == .thin)
        borders.emphasized = .thick
        #expect(borders.emphasized == .thick)
    }

    @Test("Anything people act on gets at least the interactive edge")
    func interactiveEdges() {
        let borders = Theme.Borders.highContrast
        #expect(borders.width(for: .card, isInteractive: false) == .thin)
        #expect(borders.width(for: .card, isInteractive: true) == .thick)
        #expect(borders.width(for: .bar, isInteractive: false) == .none)
        #expect(Theme.Borders.standard.width(for: .chip, isInteractive: false) == .none)
        #expect(Theme.Borders.outlined.width(for: .bar, isInteractive: true) == .thin)
    }

    @Test("A hairline is one pixel of the screen; the other widths are points")
    func borderWidths() {
        #expect(Theme.BorderWidth.hairline.points(displayScale: 3) == 1.0 / 3)
        #expect(Theme.BorderWidth.hairline.points(displayScale: 0) == 1)
        #expect(Theme.BorderWidth.none.points(displayScale: 2) == 0)
        #expect(Theme.BorderWidth.thin.points(displayScale: 2) == 1)
        #expect(Theme.BorderWidth.thick.points(displayScale: 2) == 2)
    }

    @Test("Haptics follow the theme's strength", arguments: Theme.HapticEvent.allCases)
    func haptics(event: Theme.HapticEvent) {
        #expect(Theme.Haptics.off.feedback(for: event) == nil)
        #expect(Theme.Haptics.subtle.feedback(for: event) != nil)
        let standard: SensoryFeedback = switch event {
        case .selection: .selection
        case .impact: .impact(weight: .medium)
        case .success: .success
        case .warning: .warning
        }
        #expect(Theme.Haptics.standard.feedback(for: event) == standard)
        if event != .selection {
            #expect(Theme.Haptics.subtle.feedback(for: event) == .impact(weight: .light, intensity: 0.6))
        }
    }

    @Test("Raised surfaces cast larger shadows the higher they are, and only when the theme shows height")
    func shadows() {
        #expect(Theme.Elevation.flat.shadow(level: 3) == nil)
        #expect(Theme.Elevation.raised.shadow(level: 0) == nil)
        let shadows = (1...4).compactMap { Theme.Elevation.raised.shadow(level: $0) }
        #expect(shadows.count == 4)
        for (lower, higher) in zip(shadows, shadows.dropFirst()) {
            #expect(lower.radius < higher.radius && lower.yOffset < higher.yOffset && lower.opacity < higher.opacity)
        }
        #expect(Theme.Elevation.raised.shadow(level: 9) == Theme.Elevation.raised.shadow(level: 4))
        #expect(Theme.Elevation.raised.lift(level: 4) == 1 && Theme.Elevation.flat.lift(level: 4) == 0)
    }

    @Test("A custom elevation casts its own shadows, the last past its end, and lifts in the dark as raised does")
    func customShadows() {
        let first = SurfaceShadow(radius: 1, yOffset: 1, opacity: 0.2)
        let second = SurfaceShadow(radius: 4, yOffset: 2, opacity: 0.3)
        let custom = Theme.Elevation.custom(levels: [first, second])
        #expect(custom.shadow(level: 0) == nil)
        #expect(custom.shadow(level: 1) == first)
        #expect(custom.shadow(level: 2) == second)
        #expect(custom.shadow(level: 4) == second)
        #expect(Theme.Elevation.custom(levels: []).shadow(level: 3) == nil)
        #expect(custom.lift(level: 2) == Theme.Elevation.raised.lift(level: 2))
        #expect(custom.showsHeight && !Theme.Elevation.flat.showsHeight)
        let theme = Theme(surfaces: .elevated, elevation: custom)
        let card = SurfaceLook(SurfaceRequest(role: .card), in: theme, appearance: .light)
        #expect(card.elevation == 1)
        #expect(theme.elevation.shadow(level: card.elevation) == first)
    }

    @Test("A shadow keeps its opacity from 0 to 1 and its radius from 0")
    func shadowBounds() {
        #expect(SurfaceShadow(radius: -3, yOffset: 2, opacity: 1.5) == SurfaceShadow(radius: 0, yOffset: 2, opacity: 1))
        var shadow = SurfaceShadow(radius: 2, yOffset: 1, opacity: 0.1)
        shadow.opacity = -1
        #expect(shadow.opacity == 0)
        shadow.radius = -4
        #expect(shadow.radius == 0)
        shadow.radius = .nan
        #expect(shadow.radius == 0)
        #expect(SurfaceShadow(radius: .nan, yOffset: 0, opacity: 0.1).radius == 0)
    }

    @Test("Rows and fields are never shorter than the tap minimum, and grow at a comfortable density")
    func rowHeights() {
        #expect(Theme.Density.compact.minimumRowHeight == HitArea.minimumSize)
        #expect(Theme.Density.regular.minimumRowHeight == HitArea.minimumSize)
        #expect(Theme.Density.comfortable.minimumRowHeight > HitArea.minimumSize)
    }
}
