import SwiftUI
import Testing
@testable import NamusKitUI

struct CardButtonStyleTests {
    @Test("Under a pointer, a solid card rises one level where the theme shows height")
    func hoverLifts() {
        #expect(
            CardButtonLook.hoverShadow(isHovered: true, material: .solid(elevation: 1), elevation: .raised)
                == Theme.Elevation.raised.shadow(level: 2)
        )
        #expect(
            CardButtonLook.hoverShadow(isHovered: true, material: .solid(elevation: 0), elevation: .raised)
                == Theme.Elevation.raised.shadow(level: 1)
        )
        // The highest level has nowhere higher to go, so it keeps the highest shadow.
        #expect(
            CardButtonLook.hoverShadow(isHovered: true, material: .solid(elevation: 4), elevation: .raised)
                == Theme.Elevation.raised.shadow(level: 4)
        )
    }

    @Test("A card casts no extra shadow without a pointer, in a flat theme, or on a surface that isn't solid")
    func noLift() {
        let solid = Theme.SurfaceMaterial.solid(elevation: 1)
        #expect(CardButtonLook.hoverShadow(isHovered: false, material: solid, elevation: .raised) == nil)
        #expect(CardButtonLook.hoverShadow(isHovered: true, material: solid, elevation: .flat) == nil)
        #expect(CardButtonLook.hoverShadow(isHovered: true, material: .clear, elevation: .raised) == nil)
        #expect(CardButtonLook.hoverShadow(isHovered: true, material: .glass(.regular), elevation: .raised) == nil)
    }

    @Test("Each built-in family's card lifts under a pointer only where it shows height",
          arguments: ThemeFamily.allCases)
    func families(family: ThemeFamily) {
        let theme = family.theme
        let lift = CardButtonLook.hoverShadow(
            isHovered: true,
            material: theme.surfaces[.card],
            elevation: theme.elevation
        )
        #expect((lift != nil) == (theme.elevation == .raised))
    }

    @Test("A card that people tap draws a control's edge where the theme draws one on what people act on",
          arguments: ThemeFamily.allCases)
    func edge(family: ThemeFamily) {
        let request = SurfaceRequest(role: .card, isInteractive: true)
        let look = SurfaceLook(request, in: family.theme, appearance: .light)
        let palette = family.theme.palette(for: .light)
        if family.theme.borders.width(for: .card, isInteractive: true) > .none {
            #expect(look.edge?.color == palette.outline)
        } else {
            #expect(look.edge == nil)
        }
    }

    @Test("A disabled card fades, and its surface colours what's on it as disabled")
    func disabled() {
        #expect(CardButtonLook.disabledOpacity > 0 && CardButtonLook.disabledOpacity < 1)
        #expect(SurfaceContent(role: nil, isEnabled: false) == .disabled)
    }
}
