import SwiftUI
import Testing
@testable import NamusKitUI

/// The two bubble roles: kept solid in every family (never glass), the outgoing one apart from the incoming one, and
/// what sits on either reads.
struct BubbleSurfaceTests {
    static let bubbles: [SurfaceRole] = [.outgoingBubble, .incomingBubble]

    @Test("Bubbles are content: never glass or a material, and nothing people act on", arguments: Theme.Family.allCases)
    func bubblesStaySolid(family: Theme.Family) {
        for role in Self.bubbles {
            #expect(!role.isFloating && !role.isInteractive)
            switch family.theme.surfaces[role] {
            case .solid, .tinted, .clear: break
            case .glass, .systemMaterial: Issue.record("\(family) draws \(role) on glass or a material")
            }
        }
    }

    @Test(
        "The outgoing bubble reads apart from the incoming one: by its fill, or by its side where neither is filled",
        arguments: Theme.Family.allCases
    )
    func outgoingDiffers(family: Theme.Family) {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for appearance in Appearance.allCases {
            let outgoing = SurfaceLook(SurfaceRequest(role: .outgoingBubble), in: theme, appearance: appearance)
            let incoming = SurfaceLook(SurfaceRequest(role: .incomingBubble), in: theme, appearance: appearance)
            if family == .outlined {
                #expect(outgoing.fill == nil && incoming.fill == nil)
                #expect(outgoing.edge?.width == .thin && incoming.edge?.width == .thin)
            } else {
                #expect(outgoing.fill != incoming.fill, "\(family) in \(appearance)")
                #expect(outgoing.fill == .color(theme.palette(for: appearance).accent.surface))
            }
        }
    }

    @Test("Text, quieter text and marks read on both bubbles, in every family and appearance, for a sweep of brands")
    func textReadsOnBubbles() {
        for family in Theme.Family.allCases {
            for accent in AccentSweep.seeds.prefix(12) {
                let theme = family.theme(brand: Brand(accent: accent, tintsSurfaces: true))
                for appearance in Appearance.allCases {
                    let palette = theme.palette(for: appearance)
                    let increased = appearance.isIncreasedContrast || family == .highContrast
                    let text: ContrastRequirement = increased ? .enhancedText : .text
                    let marks: ContrastRequirement = increased ? .enhancedLargeText : .nonText
                    for role in Self.bubbles {
                        for background in Self.backgrounds(role, theme: theme, appearance: appearance) {
                            let context = "\(family) \(accent) \(role) in \(appearance)"
                            #expect(text.isMet(by: palette.primaryText.contrastRatio(with: background)), "\(context)")
                            #expect(text.isMet(by: palette.secondaryText.contrastRatio(with: background)), "\(context)")
                            #expect(marks.isMet(by: palette.icon.contrastRatio(with: background)), "\(context)")
                        }
                    }
                }
            }
        }
    }

    @Test("Bubbles keep an edge where the family outlines them: thin when outlined, thick in high contrast")
    func bubbleEdges() {
        for role in Self.bubbles {
            #expect(Theme.Borders.standard[role] == .none)
            #expect(Theme.Borders.outlined[role] == .thin)
            #expect(Theme.Borders.highContrast[role] == .thick)
            let look = SurfaceLook(SurfaceRequest(role: role), in: Theme.highContrast, appearance: .light)
            #expect(look.edge?.width == .thick)
            #expect(look.edge?.color == Theme.highContrast.palette(for: .light).separator)
        }
    }

    @Test("Reduce Transparency leaves bubbles as they are: they're opaque already", arguments: Theme.Family.allCases)
    func reduceTransparency(family: Theme.Family) {
        let settings = AccessibilityPreferences(reducesTransparency: true)
        for role in Self.bubbles {
            for appearance in Appearance.allCases {
                let request = SurfaceRequest(role: role)
                #expect(
                    SurfaceLook(request, in: family.theme, appearance: appearance, settings: settings)
                        == SurfaceLook(request, in: family.theme, appearance: appearance)
                )
            }
        }
    }

    @Test("A tinted surface is its tone's quiet surface on content and its fill when floating, with no height")
    func tinted() {
        var surfaces = Theme.Surfaces.solid
        surfaces[.card] = .tinted(.success)
        surfaces[.floatingControl] = .tinted(.success)
        let theme = Theme(surfaces: surfaces, elevation: .raised)
        let palette = theme.palette(for: .light)
        let card = SurfaceLook(SurfaceRequest(role: .card), in: theme, appearance: .light)
        #expect(card.fill == .color(palette.success.surface))
        #expect(card.foreground == .palette(palette.success.text))
        #expect(card.elevation == 0)
        let floating = SurfaceLook(SurfaceRequest(role: .floatingControl), in: theme, appearance: .light)
        #expect(floating.fill == .color(palette.success.fill))
        #expect(floating.foreground == .palette(palette.success.onFill))
        let warned = SurfaceLook(SurfaceRequest(role: .card, tint: .warning), in: theme, appearance: .light)
        #expect(warned.fill == .color(palette.warning.surface), "a tint the view asks for wins")
        let disabled = SurfaceLook(SurfaceRequest(role: .card, content: .disabled), in: theme, appearance: .light)
        #expect(disabled.fill == .color(palette.surface), "a disabled surface is neutral")
    }

    @Test("Bubbles take the medium radius; the built-in families draw tails, and a theme can turn them off")
    func corners() {
        for corners in [Theme.Corners.sharp, .rounded, .round] {
            for role in Self.bubbles {
                #expect(corners.shape(for: role) == .roundedRectangle(radius: corners.medium))
            }
        }
        for family in Theme.Family.allCases {
            #expect(family.theme.components.bubble.drawsTail == nil, "\(family)")
        }
        let tailless = Theme(components: Theme.Components(bubble: BubbleTokens(drawsTail: false)))
        #expect(tailless != .glass)
    }

    /// What a bubble in `role` is drawn on: its fill, or every neutral surface where it has none.
    static func backgrounds(_ role: SurfaceRole, theme: Theme, appearance: Appearance) -> [SRGBColor] {
        let look = SurfaceLook(SurfaceRequest(role: role), in: theme, appearance: appearance)
        if case .color(let fill)? = look.fill {
            return [fill]
        }
        return PersonColor.neutralSurfaces(of: theme.palette(for: appearance))
    }
}
