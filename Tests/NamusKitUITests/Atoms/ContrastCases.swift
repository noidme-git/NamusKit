@testable import NamusKitUI

/// The palettes and surfaces the components' tests check their colours on, text and marks alike: palettes made from
/// accents that are hard to read on (the system blue, a pale yellow, a lime, white and black), in every appearance.
enum ContrastCases {
    /// One palette in one appearance, and what to call it in a failure.
    struct Case {
        let palette: Palette<SRGBColor>
        let appearance: Appearance
        let name: String

        /// The contrast a mark that isn't words needs here: 3:1, or 4.5:1 with Increase Contrast.
        var nonText: ContrastRequirement {
            appearance.isIncreasedContrast ? .enhancedLargeText : .nonText
        }

        /// The contrast text needs here: 4.5:1, or 7:1 with Increase Contrast.
        var text: ContrastRequirement {
            appearance.isIncreasedContrast ? .enhancedText : .text
        }

        /// The neutral backgrounds and surfaces marks sit on.
        var surfaces: [SRGBColor] {
            [
                palette.background,
                palette.groupedBackground,
                palette.surface,
                palette.secondarySurface,
                palette.fill
            ]
        }
    }

    /// Every palette made from the hard accents, in every appearance.
    static let cases: [Case] = {
        let accents: [SRGBColor] = [0x007AFF, 0xFFD60A, 0x84CC16, 0xFFFFFF, 0x000000]
        return accents.flatMap { accent in
            Appearance.allCases.map { appearance in
                Case(
                    palette: Theme(brand: Brand(accent: accent)).palette(for: appearance),
                    appearance: appearance,
                    name: "\(accent), \(appearance)"
                )
            }
        }
    }()
}
