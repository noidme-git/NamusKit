import Foundation

/// A colour in OKLCH: perceptual lightness, chroma and hue, from Björn Ottosson's OKLab.
///
/// Palettes are generated here because equal steps of lightness look equal, and changing lightness keeps the hue
/// people see. Conversions to sRGB reduce chroma until the colour fits the sRGB gamut, then round to 8 bits.
struct OKLCH: Hashable {
    /// From 0 (black) to 1 (white).
    var lightness: Double
    /// From 0 (grey) upwards; sRGB colours stay below about 0.33.
    var chroma: Double
    /// The hue angle, in radians.
    var hue: Double

    init(lightness: Double, chroma: Double, hue: Double) {
        self.lightness = lightness
        self.chroma = chroma
        self.hue = hue
    }

    init(_ color: SRGBColor) {
        let (red, green, blue) = color.linearComponents
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        let labL = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let labA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let labB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        lightness = labL
        chroma = (labA * labA + labB * labB).squareRoot()
        hue = atan2(labB, labA)
    }

    /// This colour with another lightness or chroma, clamped to valid values; the hue is kept.
    func with(lightness: Double? = nil, chroma: Double? = nil) -> OKLCH {
        OKLCH(lightness: min(max(lightness ?? self.lightness, 0), 1), chroma: max(chroma ?? self.chroma, 0), hue: hue)
    }

    /// The nearest sRGB colour: chroma is reduced, by bisection, until the colour is inside the gamut.
    var srgb: SRGBColor {
        if let exact = Self.srgb(lightness: lightness, chroma: chroma, hue: hue) {
            return exact
        }
        var inside = 0.0
        var outside = chroma
        for _ in 0..<20 {
            let middle = (inside + outside) / 2
            if Self.srgb(lightness: lightness, chroma: middle, hue: hue) != nil {
                inside = middle
            } else {
                outside = middle
            }
        }
        return Self.srgb(lightness: lightness, chroma: inside, hue: hue) ?? Self.clamped(lightness: lightness, hue: hue)
    }

    /// The colour at the lightness nearest this one's, moving darker or lighter, that reaches `ratio` against every
    /// one of `backgrounds`. Hue and chroma are kept (chroma only shrinks where the gamut requires it).
    ///
    /// Contrast against a set of backgrounds grows steadily as a colour moves away from them, so the boundary is
    /// found by bisection; 8-bit rounding can leave it a hair short, so the search then steps on until it passes.
    func adjusted(darker: Bool, toReach ratio: Double, against backgrounds: [SRGBColor]) -> SRGBColor {
        func reads(_ color: SRGBColor) -> Bool {
            backgrounds.allSatisfy { color.contrastRatio(with: $0) >= ratio }
        }
        let start = srgb
        if reads(start) {
            return start
        }
        var passing = darker ? 0.0 : 1.0
        var failing = lightness
        for _ in 0..<24 {
            let middle = (passing + failing) / 2
            if reads(with(lightness: middle).srgb) {
                passing = middle
            } else {
                failing = middle
            }
        }
        var lightness = passing
        var result = with(lightness: lightness).srgb
        while !reads(result), darker ? lightness > 0 : lightness < 1 {
            lightness = darker ? max(0, lightness - 0.002) : min(1, lightness + 0.002)
            result = with(lightness: lightness).srgb
        }
        return result
    }

    /// The linear sRGB components of an OKLCH colour; values outside 0...1 are out of gamut.
    private static func linear(lightness: Double, chroma: Double, hue: Double) -> (Double, Double, Double) {
        let a = chroma * cos(hue)
        let b = chroma * sin(hue)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    private static func srgb(lightness: Double, chroma: Double, hue: Double) -> SRGBColor? {
        let (red, green, blue) = linear(lightness: lightness, chroma: chroma, hue: hue)
        let tolerance = 0.0001
        guard [red, green, blue].allSatisfy({ $0 >= -tolerance && $0 <= 1 + tolerance }) else { return nil }
        return pack(red, green, blue)
    }

    private static func clamped(lightness: Double, hue: Double) -> SRGBColor {
        let (red, green, blue) = linear(lightness: lightness, chroma: 0, hue: hue)
        return pack(red, green, blue)
    }

    private static func pack(_ red: Double, _ green: Double, _ blue: Double) -> SRGBColor {
        func encode(_ value: Double) -> UInt8 {
            let value = min(max(value, 0), 1)
            let gamma = value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
            return UInt8((gamma * 255).rounded())
        }
        return SRGBColor(red: encode(red), green: encode(green), blue: encode(blue))
    }
}

/// A hue, and how strongly colours made from it take it: fully for a colourful seed, less for a greyish one, not at
/// all for a grey. Tinted surfaces and the greys of a tinted palette are washed in the accent's hue this way.
struct HueWash: Hashable {
    let hue: Double
    let strength: Double

    /// The wash of `color`: its hue, at a strength that grows with its chroma up to 0.06.
    init(_ color: OKLCH) {
        hue = color.hue
        strength = min(1, color.chroma / 0.06)
    }

    init(hue: Double, strength: Double) {
        self.hue = hue
        self.strength = strength
    }

    /// No hue at all: greys.
    static let neutral = HueWash(hue: 0, strength: 0)

    /// The colour at `lightness`, with `chroma` scaled by the wash's strength.
    func color(lightness: Double, chroma: Double) -> OKLCH {
        OKLCH(lightness: lightness, chroma: chroma * strength, hue: hue)
    }
}
