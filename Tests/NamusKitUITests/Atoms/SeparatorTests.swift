import SwiftUI
import Testing
@testable import NamusKitUI

struct SeparatorTests {
    @Test("The line is one pixel of the screen it's drawn on", arguments: [(1.0, 1.0), (2.0, 0.5), (3.0, 1.0 / 3)])
    func thickness(displayScale: CGFloat, points: CGFloat) {
        #expect(Separator.thickness(in: Theme.glass.borders, displayScale: displayScale) == points)
    }

    /// A pixel in the standard families; a point in the high-contrast family and with Increase Contrast.
    @Test(
        "The theme decides the line's thickness, in every family and appearance",
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func themedThickness(family: Theme.Family, appearance: Appearance) {
        let settings = AccessibilityPreferences(contrast: appearance.contrast)
        let borders = ResolvedTheme(theme: family.theme, settings: settings).borders
        let isThick = family == .highContrast || appearance.isIncreasedContrast
        let width: Theme.BorderWidth = isThick ? .thin : .hairline
        #expect(borders.separator == width)
        #expect(Separator.thickness(in: borders, displayScale: 3) == width.points(displayScale: 3))
    }

    @Test("An app's own borders can make separators thicker, and Increase Contrast never makes them thinner")
    func ownBorders() {
        let borders = Theme.Borders(separator: .thick) { _ in .none }
        #expect(Separator.thickness(in: borders, displayScale: 2) == 2)
        let increased = borders.resolved(for: AccessibilityPreferences(contrast: .increased))
        #expect(increased.separator == .thick)
    }

    @Test("The line starts a step of the theme's spacing in, or at the edge", arguments: Theme.Density.allCases)
    func inset(density: Theme.Density) {
        let spacing = density.spacing
        #expect(Separator.inset(nil, in: spacing) == 0)
        #expect(Separator.inset(\.large, in: spacing) == spacing.large)
        #expect(Separator.inset(\.xxLarge, in: spacing) == spacing.xxLarge)
    }
}

struct SeparatorAccessibilityTests {
    @Test("A separator is decoration, so VoiceOver skips it")
    func hidden() {
        #expect(Separator.accessibility.isHidden)
    }
}
