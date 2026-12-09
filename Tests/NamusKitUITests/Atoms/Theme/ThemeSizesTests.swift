import SwiftUI
import Testing
@testable import NamusKitUI

/// The sizes controls share, which the theme's density scales, so a compact or comfortable theme packs them as it
/// packs everything else.
struct ThemeSizesTests {
    private static let sizes: [ControlSize] = [.mini, .small, .regular, .large, .extraLarge]

    @Test("At the regular density, a picked or dragged control is 28 points across, and grows with the control size")
    func controlSides() {
        #expect(Self.sizes.map(Theme.Sizes.standard.controlSide) == [20, 24, 28, 34, 40])
        #expect(Self.sizes.map(Theme.Sizes.standard.scaled(for: .regular).controlSide) == [20, 24, 28, 34, 40])
    }

    @Test("At the regular density, a ring is 52 points across, from 32 at mini to 80 at extra large")
    func ringDiameters() {
        #expect(Self.sizes.map(Theme.Sizes.standard.ringDiameter) == [32, 40, 52, 64, 80])
    }

    @Test("Denser themes draw them smaller, and each still grows with the control size, on the 2-point grid")
    func byDensity() {
        let measures: [(Theme.Sizes) -> (ControlSize) -> CGFloat] = [
            { $0.controlSide },
            { $0.ringDiameter }
        ]
        for measure in measures {
            for size in Self.sizes {
                let compact = measure(Theme.Sizes.standard.scaled(for: .compact))(size)
                let regular = measure(Theme.Sizes.standard.scaled(for: .regular))(size)
                let comfortable = measure(Theme.Sizes.standard.scaled(for: .comfortable))(size)
                #expect(compact < regular && regular < comfortable, "\(size)")
            }
            for density in Theme.Density.allCases {
                let values = Self.sizes.map(measure(Theme.Sizes.standard.scaled(for: density)))
                #expect(values == values.sorted() && Set(values).count == values.count, "\(density): \(values)")
                #expect(values.allSatisfy { $0.truncatingRemainder(dividingBy: 2) == 0 }, "\(density): \(values)")
            }
        }
    }

    @Test("The resolved theme draws its sizes at its density, a compact one loosened at accessibility text sizes")
    func resolved() {
        let compact = Theme(density: .compact)
        let standard = ResolvedTheme(theme: compact, settings: .standard)
        #expect(standard.sizes == Theme.Sizes.standard.scaled(for: .compact))
        let large = ResolvedTheme(theme: compact, settings: AccessibilityPreferences(dynamicTypeSize: .accessibility2))
        #expect(large.sizes == Theme.Sizes.standard.scaled(for: .regular))
    }

    @Test("A theme's own sizes reach the views: a negative padding draws as zero, a negative ring at 2 points")
    func ownSizes() {
        let sizes = Theme.Sizes(
            controlPadding: { _ in Theme.ControlPadding(vertical: -2, horizontal: 30) },
            controlSide: { _ in 32 },
            ringDiameter: { _ in -1 }
        )
        let theme = Theme(sizes: sizes)
        #expect(theme != .glass)
        let resolved = ResolvedTheme(theme: theme, settings: .standard)
        #expect(resolved.sizes.controlPadding(.small) == Theme.ControlPadding(vertical: 0, horizontal: 30))
        #expect(resolved.sizes.controlSide(.mini) == 32)
        #expect(theme.sizes.ringDiameter(.large) == 0)
        // Drawn, a ring is on the 2-point grid, at least 2 points.
        #expect(resolved.sizes.ringDiameter(.large) == 2)
        #expect(ButtonMetrics(.regular, sizes: resolved.sizes).padding.horizontal == 30)
    }

    @Test("Padding scales to whole points")
    func paddingScales() {
        let padding = Theme.ControlPadding(vertical: 10, horizontal: 16)
        #expect(padding.scaled(by: 0.75) == Theme.ControlPadding(vertical: 8, horizontal: 12))
        #expect(padding.scaled(by: 1.25) == Theme.ControlPadding(vertical: 13, horizontal: 20))
    }
}
