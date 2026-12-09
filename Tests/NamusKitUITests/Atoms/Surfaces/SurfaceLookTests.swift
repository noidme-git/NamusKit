import SwiftUI
import Testing
@testable import NamusKitUI

/// What the surface atom draws in each family, and that what sits on it reads.
struct SurfaceLookTests {
    /// The states a surface in `role` is asked for: plain, selected, focused, tinted in each tone, and carrying a
    /// destructive or disabled control's label.
    static func requests(for role: SurfaceRole) -> [SurfaceRequest] {
        [
            SurfaceRequest(role: role),
            SurfaceRequest(role: role, isSelected: true),
            SurfaceRequest(role: role, isFocused: true),
            SurfaceRequest(role: role, isInteractive: true, content: .destructive),
            SurfaceRequest(role: role, isInteractive: true, content: .disabled)
        ] + Tone.allCases.map { SurfaceRequest(role: role, tint: $0) }
    }

    /// The backgrounds a clear surface can sit on: the palette's neutral surfaces.
    static func neutralBackgrounds(_ palette: Palette<SRGBColor>) -> [SRGBColor] {
        [palette.background, palette.groupedBackground, palette.surface, palette.secondarySurface, palette.fill]
    }

    /// Opaque content colours must read on what the surface fills with; on a clear surface, on every neutral
    /// background. Glass is measured by its own tests; system materials and regular glass keep the content's own
    /// colour.
    /// The swatch read the glass colours' own constant for this, so two owners defined how disabled content fades.
    @Test("Disabled content keeping its own colours fades to the theme's disabled opacity; other content doesn't")
    func disabledOpacity() {
        let opacities = Theme.Opacities(disabled: 0.4)
        #expect(SurfaceContent.disabled.opacity(in: opacities) == 0.4)
        #expect(SurfaceContent.standard.opacity(in: opacities) == 1)
        #expect(SurfaceContent.destructive.opacity(in: opacities) == 1)
        let disabled = SurfaceRequest(role: .floatingControl, content: .disabled)
        #expect(SurfaceLook(disabled, in: .glass, appearance: .light).foreground == .own(opacity: 0.5))
        let faded = Theme(opacities: opacities)
        #expect(SurfaceLook(disabled, in: faded, appearance: .light).foreground == .own(opacity: 0.4))
    }

    @Test("Content reads on every surface of every family, in every appearance", arguments: Theme.Family.allCases)
    func contentReads(family: Theme.Family) {
        for brand in [Brand.standard, Brand(accent: 0xFFD60A, tintsSurfaces: true)] {
            let theme = family.theme(brand: brand)
            for appearance in Appearance.allCases {
                let palette = theme.palette(for: appearance)
                let increased = appearance.contrast == .increased || family == .highContrast
                for role in SurfaceRole.allCases {
                    for request in Self.requests(for: role) {
                        let look = SurfaceLook(request, in: theme, appearance: appearance)
                        guard look.liquidGlass == nil, case .palette(let content) = look.foreground else { continue }
                        let backgrounds: [SRGBColor] = switch look.fill {
                        case .color(let fill)?: [fill]
                        case .material?: []
                        case nil: Self.neutralBackgrounds(palette)
                        }
                        let needed: ContrastRequirement = request.content == .disabled
                            ? .nonText
                            : increased ? .enhancedText : .text
                        for background in backgrounds {
                            let ratio = content.contrastRatio(with: background)
                            let drawn = "\(family) \(brand.accent) \(role) \(request) in \(appearance): \(ratio)"
                            #expect(needed.isMet(by: ratio), "\(drawn)")
                        }
                    }
                }
            }
        }
    }

    @Test("Raised surfaces lift towards the fill in the dark, and stay the surface in the light")
    func raisedSurfaces() {
        let theme = Theme.elevated
        for appearance in Appearance.allCases {
            let palette = theme.palette(for: appearance)
            #expect(theme.raisedSurface(0, in: appearance) == palette.surface)
            if appearance.colorScheme == .dark {
                #expect(theme.raisedSurface(4, in: appearance) == palette.fill)
                let lifts = (0...4).map { theme.raisedSurface($0, in: appearance).relativeLuminance }
                #expect(lifts == lifts.sorted(), "\(appearance): \(lifts)")
            } else {
                #expect(theme.raisedSurface(4, in: appearance) == palette.surface)
            }
        }
    }

    @Test("Text reads on every raised surface, for a sweep of brands", arguments: AccentSweep.seeds.prefix(30))
    func textReadsOnRaisedSurfaces(accent: SRGBColor) {
        for tintsSurfaces in [false, true] {
            let theme = Theme.elevated(brand: Brand(accent: accent, tintsSurfaces: tintsSurfaces))
            for appearance in Appearance.allCases where appearance.colorScheme == .dark {
                let palette = theme.palette(for: appearance)
                let needed: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
                for level in Theme.Elevation.heights {
                    let surface = theme.raisedSurface(level, in: appearance)
                    for text in [palette.primaryText, palette.secondaryText] {
                        let ratio = text.contrastRatio(with: surface)
                        let drawn = "\(accent) tinted: \(tintsSurfaces), level \(level) in \(appearance)"
                        #expect(needed.isMet(by: ratio), "\(drawn): \(ratio)")
                    }
                }
            }
        }
    }

    @Test("The elevated family draws each role at its height, and the others draw none")
    func heights() {
        let heights = SurfaceRole.allCases.map {
            SurfaceLook(SurfaceRequest(role: $0), in: Theme.elevated, appearance: .light).elevation
        }
        #expect(heights == [0, 1, 0, 0, 2, 3, 3, 4, 3, 0, 1])
        for family in Theme.Family.allCases where family != .elevated {
            for role in SurfaceRole.allCases {
                #expect(SurfaceLook(SurfaceRequest(role: role), in: family.theme, appearance: .light).elevation == 0)
            }
        }
    }

    @Test("A raised card in the dark takes its lighter tone")
    func darkCardIsLifted() {
        let look = SurfaceLook(SurfaceRequest(role: .card), in: Theme.elevated, appearance: .dark)
        #expect(look.fill == .color(Theme.elevated.raisedSurface(1, in: .dark)))
        #expect(look.fill != .color(Theme.elevated.palette(for: .dark).surface))
    }

    @Test("A raised surface stands a level higher in the elevated family: the next level's shadow in the light")
    func raiseInTheLight() {
        let card = SurfaceRequest(role: .card, isInteractive: true)
        var raised = card
        raised.raise = 1
        let resting = SurfaceLook(card, in: Theme.elevated, appearance: .light)
        let look = SurfaceLook(raised, in: Theme.elevated, appearance: .light)
        #expect(resting.elevation == 1)
        #expect(look.elevation == 2)
        let elevation = Theme.elevated.elevation
        #expect(elevation.shadow(level: look.elevation) == Theme.Elevation.raised.shadow(level: 2))
        #expect(elevation.shadow(level: look.elevation) != elevation.shadow(level: resting.elevation))
        // A light surface shows its height by its shadow alone.
        #expect(look.fill == resting.fill)
    }

    @Test("A raised surface stands a level higher in the elevated family: the next level's lighter tone in the dark")
    func raiseInTheDark() {
        var raised = SurfaceRequest(role: .card, isInteractive: true)
        raised.raise = 1
        let look = SurfaceLook(raised, in: Theme.elevated, appearance: .dark)
        #expect(look.elevation == 2)
        #expect(look.fill == .color(Theme.elevated.raisedSurface(2, in: .dark)))
        #expect(look.fill != .color(Theme.elevated.raisedSurface(1, in: .dark)))
    }

    @Test("A surface at the highest level has nowhere higher to rise")
    func raiseStopsAtTheTop() {
        var menu = SurfaceRequest(role: .menu)
        menu.raise = 1
        for appearance in [Appearance.light, .dark] {
            let look = SurfaceLook(menu, in: Theme.elevated, appearance: appearance)
            #expect(look.elevation == Theme.Elevation.heights.upperBound)
            #expect(look == SurfaceLook(SurfaceRequest(role: .menu), in: Theme.elevated, appearance: appearance))
        }
    }

    @Test("A raise changes nothing in a family that doesn't show height", arguments: Theme.Family.allCases.filter {
        $0 != .elevated
    })
    func raiseWithoutHeight(family: Theme.Family) {
        for role in SurfaceRole.allCases {
            for appearance in Appearance.allCases {
                let request = SurfaceRequest(role: role, isInteractive: true)
                var raised = request
                raised.raise = 1
                #expect(
                    SurfaceLook(raised, in: family.theme, appearance: appearance)
                        == SurfaceLook(request, in: family.theme, appearance: appearance),
                    "\(family), \(role), \(appearance)"
                )
            }
        }
    }

    @Test("Outlined cards have no fill and a separator edge; outlined chips a control's edge")
    func outlined() {
        let palette = Theme.outlined.palette(for: .light)
        let card = SurfaceLook(SurfaceRequest(role: .card), in: Theme.outlined, appearance: .light)
        #expect(card.fill == nil)
        #expect(card.edge?.color == palette.separator && card.edge?.width == .thin)
        #expect(card.foreground == .palette(palette.primaryText))
        let chip = SurfaceLook(SurfaceRequest(role: .chip), in: Theme.outlined, appearance: .light)
        #expect(chip.fill == nil)
        #expect(chip.edge?.color == palette.outline)
        let selectedChip = SurfaceRequest(role: .chip, isSelected: true)
        let selected = SurfaceLook(selectedChip, in: Theme.outlined, appearance: .light)
        #expect(selected.fill == .color(palette.accent.surface))
        #expect(selected.edge?.color == palette.accent.text && selected.edge?.width == .thick)
    }

    @Test("High contrast draws thick edges on everything people act on")
    func highContrastEdges() {
        for role in [SurfaceRole.field, .chip, .floatingControl] {
            let look = SurfaceLook(SurfaceRequest(role: role), in: Theme.highContrast, appearance: .light)
            #expect(look.edge?.width == .thick, "\(role)")
            #expect(look.liquidGlass == nil)
        }
    }

    @Test("Glass draws its own edge, and takes only the focused, invalid and selected ones")
    func glassEdges() {
        let theme = Theme.glass
        let control = SurfaceRequest(role: .floatingControl, isInteractive: true)
        let resting = SurfaceLook(control, in: theme, appearance: .light)
        #expect(resting.liquidGlass != nil && resting.edge == nil)
        let focusedControl = SurfaceRequest(role: .floatingControl, isFocused: true)
        let focused = SurfaceLook(focusedControl, in: theme, appearance: .light)
        #expect(focused.edge?.color == theme.palette(for: .light).accent.text)
    }

    @Test("A floating surface in a tone takes its fill; a content surface its quiet surface")
    func tintProminence() {
        let palette = Theme.solid.palette(for: .light)
        let tinted = SurfaceRequest(role: .floatingControl, tint: .success)
        let floating = SurfaceLook(tinted, in: .solid, appearance: .light)
        #expect(floating.fill == .color(palette.success.fill))
        #expect(floating.foreground == .palette(palette.success.onFill))
        let card = SurfaceLook(SurfaceRequest(role: .card, tint: .success), in: .solid, appearance: .light)
        #expect(card.fill == .color(palette.success.surface))
        #expect(card.foreground == .palette(palette.success.text))
    }

    @Test("A destructive control turns a tinted surface to danger, and an untinted one's label")
    func destructive() {
        let palette = Theme.solid.palette(for: .dark)
        let tinted = SurfaceRequest(role: .floatingControl, tint: .accent, content: .destructive)
        #expect(SurfaceLook(tinted, in: .solid, appearance: .dark).fill == .color(palette.danger.fill))
        let plain = SurfaceRequest(role: .floatingControl, content: .destructive)
        #expect(SurfaceLook(plain, in: .solid, appearance: .dark).foreground == .palette(palette.danger.text))
    }

    @Test("A disabled control's surface is neutral, whatever its tint")
    func disabled() {
        let palette = Theme.solid.palette(for: .light)
        let request = SurfaceRequest(role: .floatingControl, tint: .accent, isSelected: true, content: .disabled)
        let look = SurfaceLook(request, in: .solid, appearance: .light)
        #expect(look.fill == .color(palette.surface))
        #expect(look.foreground == .palette(palette.secondaryText))
    }

    @Test("A system material blurs, and keeps the content's own colour")
    func systemMaterial() {
        var theme = Theme.glass
        theme.surfaces[.card] = .systemMaterial(.regular)
        let look = SurfaceLook(SurfaceRequest(role: .card), in: theme, appearance: .light)
        #expect(look.fill == .material(.regular))
        #expect(look.foreground == .own(opacity: 1))
    }
}
