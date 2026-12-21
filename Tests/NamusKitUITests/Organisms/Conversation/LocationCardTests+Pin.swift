import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The place's pin over the map. It was the accent's symbol straight on the app's snapshot, so on a map near the
/// accent's colour, such as a lake under a blue accent, it all but vanished.
extension LocationCardTests {
    @Test(
        "Over the map, the place's pin stands on the surface over media, which its symbol reads on in every theme",
        arguments: Theme.Family.allCases
    )
    func pinOverMap(family: Theme.Family) {
        #expect(LocationCardLook.pinSurface == .overlayOnMedia, "as every mark over a picture")
        for appearance in Appearance.allCases {
            let look = SurfaceLook(SurfaceRequest(role: LocationCardLook.pinSurface), in: family.theme,
                                   appearance: appearance)
            guard case .color(let fill)? = look.fill, case .palette(let mark) = look.foreground else {
                // Clear glass over the map: the kit measures the content glass draws for every tone.
                #expect(look.liquidGlass != nil, "\(family), \(appearance): the pin has a backing")
                continue
            }
            // An opaque disc under the symbol: whatever the map's colour, the pin reads on its own backing.
            let ratio = mark.contrastRatio(with: fill)
            #expect(ContrastRequirement.nonText.isMet(by: ratio), "\(family), \(appearance): \(ratio):1")
        }
    }
}
