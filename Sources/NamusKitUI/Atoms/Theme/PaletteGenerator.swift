import Foundation

/// Works out a palette from a brand, for one appearance.
///
/// The surfaces are the system's neutral greys, or a faint wash of the accent's hue. Each tone takes its seed colour
/// as its fill, moved only as far as its content colour needs, and derives a quiet surface and a text colour from the
/// same hue. Text and icon colours start from a grey and move darker (light) or lighter (dark) until they read on every
/// surface, fill and tone surface; the outline starts from a pale grey and moves only until it reads on the neutral
/// surfaces, so a control's edge is as light as it may be. Targets carry a small margin over WCAG's minimums, so other
/// tools' rounding agrees.
enum PaletteGenerator {
    /// The margin each target carries over its WCAG minimum.
    static let margin = 0.05

    /// Below this contrast with white, a seed is too light to carry white content even as large text; such a seed
    /// keeps its brightness and carries dark content instead (yellows, limes, oranges).
    static let lightSeedThreshold = ContrastRequirement.largeText.minimumRatio

    /// Seeds greyer than this carry white content in a light appearance whatever their lightness, so a near-white
    /// accent becomes a visible grey instead of a white fill on a white screen.
    static let minimumBrightChroma = 0.05

    /// A bright seed paler than this (in OKLCH lightness) is deepened to it, so a pastel fill still shows on white.
    static let maximumBrightLightness = 0.9

    static func palette(for brand: Brand, in appearance: Appearance) -> Palette<SRGBColor> {
        let isDark = appearance.isDark
        let isIncreased = appearance.isIncreasedContrast
        let text = (isIncreased ? ContrastRequirement.enhancedText : .text).minimumRatio + margin
        let nonText = (isIncreased ? ContrastRequirement.enhancedLargeText : .nonText).minimumRatio + margin
        let wash = brand.tintsSurfaces ? HueWash(OKLCH(brand.accent)) : .neutral
        let surfaces = brand.tintsSurfaces
            ? Surfaces.tinted(wash, isDark: isDark, increasedContrast: isIncreased)
            : Surfaces.neutral(isDark: isDark, increasedContrast: isIncreased)

        func tone(_ tone: Tone) -> ToneColors<SRGBColor> {
            toneColors(seed: brand[tone], isDark: isDark, ratio: text, neutralSurfaces: surfaces.textBackgrounds)
        }
        let accent = tone(.accent)
        let success = tone(.success)
        let warning = tone(.warning)
        let danger = tone(.danger)

        let textBackgrounds = surfaces.textBackgrounds + [accent, success, warning, danger].map(\.surface)
        func readable(lightness: Double, chroma: Double, reaching ratio: Double) -> SRGBColor {
            wash.color(lightness: lightness, chroma: chroma)
                .adjusted(toReach: ratio, against: textBackgrounds)
        }

        return Palette(
            background: surfaces.background,
            groupedBackground: surfaces.groupedBackground,
            surface: surfaces.surface,
            secondarySurface: surfaces.secondarySurface,
            fill: surfaces.fill,
            separator: surfaces.separator,
            outline: wash.color(lightness: isDark ? 0.40 : 0.80, chroma: isDark ? 0.016 : 0.018)
                .adjusted(toReach: nonText, against: surfaces.textBackgrounds),
            primaryText: brand.tintsSurfaces
                ? readable(lightness: isDark ? 0.96 : 0.17, chroma: isDark ? 0.006 : 0.012, reaching: text)
                : (isDark ? .white : .black),
            secondaryText: readable(lightness: isDark ? 0.76 : 0.52, chroma: isDark ? 0.018 : 0.022, reaching: text),
            icon: readable(lightness: isDark ? 0.62 : 0.64, chroma: isDark ? 0.016 : 0.018, reaching: nonText),
            accent: accent,
            success: success,
            warning: warning,
            danger: danger
        )
    }

    /// A tone's fill and the content on it, its quiet surface, and its text colour.
    ///
    /// In a light appearance the fill carries white content, darkened as far as white needs, unless the seed is too
    /// light for white even as large text; then the fill stays bright and carries a deep shade of its own hue. In a
    /// dark appearance the fill always carries the deep shade, lightened as far as it needs, so it stands out on
    /// dark surfaces. The text colour reads on the neutral surfaces and on the tone's own surface.
    static func toneColors(
        seed: SRGBColor,
        isDark: Bool,
        ratio: Double,
        neutralSurfaces: [SRGBColor]
    ) -> ToneColors<SRGBColor> {
        let color = OKLCH(seed)
        let deepShade = color.with(lightness: 0.22, chroma: min(color.chroma * 0.5, 0.045)).srgb
        let fill: SRGBColor
        let onFill: SRGBColor
        if isDark {
            onFill = deepShade
            fill = seed.adjusted(toReach: ratio, against: [deepShade])
        } else if seed.contrastRatio(with: .white) >= lightSeedThreshold || color.chroma < minimumBrightChroma {
            onFill = .white
            fill = seed.adjusted(toReach: ratio, against: [.white])
        } else {
            onFill = deepShade
            let bright = color.lightness > maximumBrightLightness
                ? color.with(lightness: maximumBrightLightness).srgb
                : seed
            fill = bright.adjusted(toReach: ratio, against: [deepShade])
        }
        let surface = toneSurface(seed: seed, isDark: isDark)
        let text = fill.adjusted(toReach: ratio, against: neutralSurfaces + [surface])
        return ToneColors(fill: fill, onFill: onFill, surface: surface, text: text)
    }

    /// A quiet background in a tone's hue: near-white in a light appearance, a dark tint in a dark one.
    static func toneSurface(seed: SRGBColor, isDark: Bool) -> SRGBColor {
        let color = OKLCH(seed)
        return isDark
            ? color.with(lightness: 0.30, chroma: min(color.chroma * 0.45, 0.06)).srgb
            : color.with(lightness: 0.95, chroma: min(color.chroma * 0.3, 0.04)).srgb
    }
}

/// A palette's backgrounds, surfaces and fill, and the separator drawn on them.
struct Surfaces: Hashable {
    var background: SRGBColor
    var groupedBackground: SRGBColor
    var surface: SRGBColor
    var secondarySurface: SRGBColor
    var fill: SRGBColor
    var separator: SRGBColor

    /// Everything text is drawn on (the separator is a line, not a background).
    var textBackgrounds: [SRGBColor] {
        [background, groupedBackground, surface, secondarySurface, fill]
    }

    /// The system's own greys: its background, grouped background, secondary grouped background, secondary
    /// background, fill (gray 5) and opaque separator, with their Increase Contrast values.
    static func neutral(isDark: Bool, increasedContrast: Bool) -> Surfaces {
        switch (isDark, increasedContrast) {
        case (false, false):
            Surfaces(
                background: 0xFFFFFF, groupedBackground: 0xF2F2F7, surface: 0xFFFFFF,
                secondarySurface: 0xF2F2F7, fill: 0xE5E5EA, separator: 0xC6C6C8
            )
        case (false, true):
            Surfaces(
                background: 0xFFFFFF, groupedBackground: 0xEBEBF0, surface: 0xFFFFFF,
                secondarySurface: 0xEBEBF0, fill: 0xD8D8DC, separator: 0x9E9EA3
            )
        case (true, false):
            Surfaces(
                background: 0x000000, groupedBackground: 0x000000, surface: 0x1C1C1E,
                secondarySurface: 0x1C1C1E, fill: 0x2C2C2E, separator: 0x38383A
            )
        case (true, true):
            Surfaces(
                background: 0x000000, groupedBackground: 0x000000, surface: 0x242426,
                secondarySurface: 0x242426, fill: 0x363638, separator: 0x5A5A5E
            )
        }
    }

    /// Surfaces washed in a hue, at the system's lightness steps.
    static func tinted(_ wash: HueWash, isDark: Bool, increasedContrast: Bool) -> Surfaces {
        func color(_ lightness: Double, _ chroma: Double) -> SRGBColor {
            wash.color(lightness: lightness, chroma: chroma).srgb
        }
        return isDark
            ? Surfaces(
                background: color(0.165, 0.013),
                groupedBackground: color(0.135, 0.011),
                surface: color(0.215, 0.016),
                secondarySurface: color(0.235, 0.019),
                fill: color(0.285, 0.02),
                separator: color(increasedContrast ? 0.45 : 0.335, 0.016)
            )
            : Surfaces(
                background: color(0.984, 0.007),
                groupedBackground: color(0.958, 0.014),
                surface: color(0.995, 0.004),
                secondarySurface: color(0.952, 0.018),
                fill: color(0.925, 0.022),
                separator: color(increasedContrast ? 0.74 : 0.86, 0.016)
            )
    }
}
