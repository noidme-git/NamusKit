import SwiftUI
import Testing
@testable import NamusKitUI

/// A watermark: its copies cover the whole view at its angle, its colours come from the theme, and VoiceOver skips
/// it.
struct WatermarkTests {
    @Test("The copies reach past every corner of the view, whatever its shape", arguments: [
        CGSize(width: 100, height: 80), CGSize(width: 390, height: 120), CGSize(width: 60, height: 600)
    ])
    func covers(size: CGSize) {
        let tile = CGSize(width: 40, height: 10)
        let spacing: CGFloat = 32
        let points = WatermarkLayout.positions(tile: tile, spacing: spacing, covering: size)
        let reach = (size.width * size.width + size.height * size.height).squareRoot() / 2
        // The view's corners are within `reach` of its middle at any angle, so the copies must span that far.
        #expect((points.map(\.x).max() ?? 0) >= reach)
        #expect((points.map(\.x).min() ?? 0) <= -reach + tile.width)
        #expect((points.map(\.y).max() ?? 0) >= reach - tile.height - spacing)
        #expect((points.map(\.y).min() ?? 0) <= -reach + tile.height + spacing)
    }

    /// The test compared the palettes, never `WatermarkLook`: swapping its ink and edge still passed.
    @Test("The mark is faint, at an angle, a light ink with a dark edge from the theme's palettes",
          arguments: Theme.Family.allCases)
    @MainActor
    func look(family: Theme.Family) {
        #expect(WatermarkLayout.opacity > 0 && WatermarkLayout.opacity < 0.5)
        #expect(WatermarkLayout.angle.degrees != 0)
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let settings = AccessibilityPreferences(contrast: contrast)
            let look = WatermarkLook(ResolvedTheme(theme: family.theme, settings: settings))
            let dark = family.theme.palette(for: Appearance(colorScheme: .dark, contrast: contrast))
            let light = family.theme.palette(for: Appearance(colorScheme: .light, contrast: contrast))
            #expect(look.ink == dark.primaryText && look.edge == light.primaryText)
            #expect(look.ink.relativeLuminance > look.edge.relativeLuminance, "the ink is lighter than its edge")
        }
        #expect(WatermarkLayout.accessibility == .hidden)
    }
}
