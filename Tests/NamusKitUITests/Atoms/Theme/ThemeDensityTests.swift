import SwiftUI
import Testing
@testable import NamusKitUI

/// The sizes of controls that the theme's density gives, so a compact or comfortable theme packs them as it packs
/// everything else.
struct ThemeDensityTests {
    private static let sizes: [ControlSize] = [.mini, .small, .regular, .large, .extraLarge]

    @Test("At the regular density, a picked or dragged control is 28 points across, and grows with the control size")
    func controlSides() {
        #expect(Self.sizes.map(Theme.Density.regular.controlSide) == [20, 24, 28, 34, 40])
    }

    @Test("At the regular density, a ring gauge is 52 points across, from 32 at mini to 80 at extra large")
    func gaugeDiameters() {
        #expect(Self.sizes.map(Theme.Density.regular.gaugeDiameter) == [32, 40, 52, 64, 80])
    }

    @Test("Denser themes draw them smaller, and each still grows with the control size, on the 2-point grid")
    func byDensity() {
        let measures: [(Theme.Density) -> (ControlSize) -> CGFloat] = [
            { $0.controlSide },
            { $0.gaugeDiameter }
        ]
        for measure in measures {
            for size in Self.sizes {
                let compact = measure(.compact)(size)
                let regular = measure(.regular)(size)
                let comfortable = measure(.comfortable)(size)
                #expect(compact < regular && regular < comfortable, "\(size)")
            }
            for density in Theme.Density.allCases {
                let values = Self.sizes.map(measure(density))
                #expect(values == values.sorted() && Set(values).count == values.count, "\(density): \(values)")
                #expect(values.allSatisfy { $0.truncatingRemainder(dividingBy: 2) == 0 }, "\(density): \(values)")
            }
        }
    }
}
