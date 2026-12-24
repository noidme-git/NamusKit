import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct CardSurfaceButtonStyleTests {
    @Test("A card that people tap draws a control's edge where the theme draws one on what people act on",
          arguments: Theme.Family.allCases)
    func edge(family: Theme.Family) {
        let request = SurfaceRequest(role: .card, isInteractive: true)
        let look = SurfaceLook(request, in: family.theme, appearance: .light)
        let palette = family.theme.palette(for: .light)
        if family.theme.borders.width(for: .card, isInteractive: true) > .none {
            #expect(look.edge?.color == palette.outline)
        } else {
            #expect(look.edge == nil)
        }
    }

    /// The kit has one disabled look for buttons: neutral, with the label in the secondary text colour, and no fade.
    @Test("A disabled card colours what's on it as the kit's other disabled buttons colour their labels",
          arguments: Theme.Family.allCases)
    func disabled(family: Theme.Family) {
        #expect(SurfaceContent(role: nil, isEnabled: false) == .disabled)
        #expect(SurfaceContent(role: .destructive, isEnabled: false) == .disabled)
        for appearance in [Appearance.light, .dark] {
            let palette = family.theme.palette(for: appearance)
            let request = SurfaceRequest(role: .card, isInteractive: true, content: .disabled)
            let look = SurfaceLook(request, in: family.theme, appearance: appearance)
            let button = ButtonColors.colors(.prominent, tone: .accent, isEnabled: false, in: palette)
            #expect(look.foreground == .palette(button.label), "\(family), \(appearance)")
        }
    }

    /// The card was the one kit button whose label didn't apply it, so nothing proved it took the focus ring and taps.
    @Test("A card's label is a kit button's: read as the system reads a button, taking taps over the minimum area")
    @MainActor
    func label() {
        let card = Button {} label: {
            Text(verbatim: "Open")
        }
        .buttonStyle(.cardSurface)
        #expect(AppliedAccessibilityReading.values(in: card).contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("A selected card takes the theme's selected look: the accent, and the edge where it outlines selection",
          arguments: Theme.Family.allCases)
    func selected(family: Theme.Family) {
        for appearance in [Appearance.light, .dark] {
            let resting = CardSurfaceButtonStyle.request(isSelected: false, role: nil, isEnabled: true, raise: 0)
            let chosen = CardSurfaceButtonStyle.request(isSelected: true, role: nil, isEnabled: true, raise: 0)
            #expect(chosen.tone == .accent && resting.tone == nil)
            #expect(chosen.edge == .selected)
            let restingLook = SurfaceLook(resting, in: family.theme, appearance: appearance)
            let chosenLook = SurfaceLook(chosen, in: family.theme, appearance: appearance)
            #expect(
                chosenLook.edge?.color != restingLook.edge?.color || chosenLook.fill != restingLook.fill
                    || chosenLook.liquidGlass?.tint != restingLook.liquidGlass?.tint,
                "\(family), \(appearance): a selected card looks the same as one at rest"
            )
        }
    }
}
