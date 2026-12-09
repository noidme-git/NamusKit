import SwiftUI

/// A colour that follows the appearance it is drawn in: light or dark, at standard or increased contrast.
///
/// SwiftUI resolves it against the environment of the place it's drawn, so a part of a screen that is always dark
/// (a photo viewer, a call) under a light screen still gets the dark colour. It is a plain value: two adaptive
/// colours with the same values are equal, so views that receive them again aren't drawn again.
struct AdaptiveColor: ShapeStyle, Hashable {
    let values: AppearanceValues<SRGBColor>

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        values[Appearance(environment)].resolved
    }

    /// The colour for `appearance`.
    func value(in appearance: Appearance) -> SRGBColor {
        values[appearance]
    }
}

extension Palette where Value == Color {
    /// A palette whose colours follow the appearance they are drawn in, from one palette per appearance.
    init(adapting palettes: AppearanceValues<Palette<SRGBColor>>) {
        self = palettes.light
            .zip(palettes.dark)
            .zip(palettes.lightIncreasedContrast)
            .zip(palettes.darkIncreasedContrast)
            .map { combined in
                let (((light, dark), lightIncreasedContrast), darkIncreasedContrast) = combined
                return Color(AdaptiveColor(values: AppearanceValues { appearance in
                    switch (appearance.isDark, appearance.isIncreasedContrast) {
                    case (false, false): light
                    case (true, false): dark
                    case (false, true): lightIncreasedContrast
                    case (true, true): darkIncreasedContrast
                    }
                }))
            }
    }
}
