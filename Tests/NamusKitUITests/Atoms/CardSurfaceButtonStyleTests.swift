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
}
