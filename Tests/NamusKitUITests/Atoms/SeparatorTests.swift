import CoreGraphics
import Testing
@testable import NamusKitUI

struct SeparatorTests {
    @Test("The line is one pixel of the screen it's drawn on", arguments: [(1.0, 1.0), (2.0, 0.5), (3.0, 1.0 / 3)])
    func thickness(displayScale: CGFloat, points: CGFloat) {
        #expect(Separator.thickness(displayScale: displayScale) == points)
    }

    @Test("The line starts a step of the theme's spacing in, or at the edge", arguments: Theme.Density.allCases)
    func inset(density: Theme.Density) {
        let spacing = density.spacing
        #expect(Separator.inset(nil, in: spacing) == 0)
        #expect(Separator.inset(\.large, in: spacing) == spacing.large)
        #expect(Separator.inset(\.xxLarge, in: spacing) == spacing.xxLarge)
    }
}
