import Foundation

/// A person's own colours in a theme: a soft surface in their hue, such as an avatar's circle, and a deep or bright
/// shade of the same hue that reads on it as text, such as their initials.
///
/// The theme decides them, so every view that colours a person agrees: one seed, such as a stable identifier, picks
/// one hue the same way on every device, and the theme works out the colours in each appearance, the text reading on
/// the surface at the theme's text contrast: WCAG AA, or AAA with Increase Contrast and in palettes made for it, as
/// the high-contrast family's are. Read them with ``ResolvedTheme``'s `personColors(seed:)`.
struct PersonColors<Value> {
    /// The person's surface: a soft shade of their hue.
    var surface: Value
    /// Text and symbols on ``surface``, in a deep (light) or bright (dark) shade of the same hue.
    var text: Value
}

extension PersonColors: Sendable where Value: Sendable {}
extension PersonColors: Equatable where Value: Equatable {}
extension PersonColors: Hashable where Value: Hashable {}

extension PersonColors where Value == SRGBColor {
    /// The surface's lightness in OKLCH: pale in a light appearance, deep in a dark one.
    static let surfaceLightness = (light: 0.90, dark: 0.40)
    /// The surface's chroma in OKLCH: soft, so the text in the same hue stands out on it.
    static let surfaceChroma = (light: 0.06, dark: 0.09)
    /// The lightness the text starts from, before it's moved as far as it needs to read on the surface.
    static let textLightness = (light: 0.42, dark: 0.90)
    /// The text's chroma in OKLCH.
    static let textChroma = (light: 0.12, dark: 0.08)

    /// A person's colours for `hue`, in whole degrees, in `appearance`, with the text reaching `requirement` on the
    /// surface, with the palette generator's margin. Searching for the text takes a little work: a theme keeps each
    /// hue's colours once worked out.
    init(hue degrees: Int, appearance: Appearance, requirement: ContrastRequirement) {
        let hue = Double(degrees) * .pi / 180
        let isDark = appearance.isDark
        let surface = OKLCH(
            lightness: isDark ? Self.surfaceLightness.dark : Self.surfaceLightness.light,
            chroma: isDark ? Self.surfaceChroma.dark : Self.surfaceChroma.light,
            hue: hue
        ).srgb
        let text = OKLCH(
            lightness: isDark ? Self.textLightness.dark : Self.textLightness.light,
            chroma: isDark ? Self.textChroma.dark : Self.textChroma.light,
            hue: hue
        )
        self.surface = surface
        self.text = text.adjusted(toReach: requirement.minimumRatio + PaletteGenerator.margin, against: [surface])
    }
}

/// How a seed picks a person's hue.
enum PersonHue {
    /// A stable hue for `seed`, in whole degrees from 0 to 359: FNV-1a over its UTF-8 bytes, the same on every device
    /// and every launch (Swift's own hashing changes between launches).
    static func degrees(for seed: String) -> Int {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in seed.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return Int(hash % 360)
    }
}
