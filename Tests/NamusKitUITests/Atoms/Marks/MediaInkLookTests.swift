import SwiftUI
import Testing
@testable import NamusKitUI

/// The ink the kit draws over a picture that can be light or dark anywhere, such as a camera's view or a photo shown
/// to one person: one look that a viewfinder's corners and a watermark both take.
struct MediaInkLookTests {
    @Test("A light ink with a dark edge, from the theme's palettes, that read against each other",
          arguments: Theme.Family.allCases)
    @MainActor
    func look(family: Theme.Family) {
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let look = MediaInkLook(
                ResolvedTheme(theme: family.theme, settings: AccessibilityPreferences(contrast: contrast))
            )
            let dark = family.theme.palette(for: Appearance(colorScheme: .dark, contrast: contrast))
            let light = family.theme.palette(for: Appearance(colorScheme: .light, contrast: contrast))
            #expect(look.ink == dark.primaryText && look.edge == light.primaryText, "\(family), \(contrast)")
            #expect(look.ink.relativeLuminance > look.edge.relativeLuminance, "the ink is lighter than its edge")
            #expect(ContrastRequirement.nonText.isMet(by: look.ink.contrastRatio(with: look.edge)), "\(family)")
        }
    }
}
