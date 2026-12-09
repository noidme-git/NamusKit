@testable import NamusKitUI

/// What text needs to read, shared by the tests of the views that colour text.
enum TextContrast {
    /// The contrast text needs in `appearance`: WCAG AA, or AAA with increased contrast.
    static func requirement(in appearance: Appearance) -> ContrastRequirement {
        appearance.isIncreasedContrast ? .enhancedText : .text
    }

    /// The backgrounds, surfaces and fill every text colour of `palette` reads on.
    static func neutralSurfaces(of palette: Palette<SRGBColor>) -> [SRGBColor] {
        [palette.background, palette.groupedBackground, palette.surface, palette.secondarySurface, palette.fill]
    }
}
