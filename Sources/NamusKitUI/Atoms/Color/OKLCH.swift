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

    /// The colour in OKLCH. The long, medium and short cone responses come from linear sRGB, then OKLab from their
    /// cube roots, then chroma and hue from OKLab's a and b. A grey has no chroma and no hue: the matrices would
    /// leave a trace of both, enough to tip a channel's rounding when the grey's lightness is searched.
    init(_ color: SRGBColor) {
        let rgb = color.linear
        guard color.red != color.green || color.green != color.blue else {
            lightness = cbrt(rgb.red)
            chroma = 0
            hue = 0
            return
        }
        let long = cbrt(0.4122214708 * rgb.red + 0.5363325363 * rgb.green + 0.0514459929 * rgb.blue)
        let medium = cbrt(0.2119034982 * rgb.red + 0.6806995451 * rgb.green + 0.1073969566 * rgb.blue)
        let short = cbrt(0.0883024619 * rgb.red + 0.2817188376 * rgb.green + 0.6299787005 * rgb.blue)
        let labA = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
        let labB = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
        lightness = 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short
        chroma = (labA * labA + labB * labB).squareRoot()
        hue = atan2(labB, labA)
    }

    /// This colour with another lightness or chroma, clamped to valid values; the hue is kept.
    func with(lightness: Double? = nil, chroma: Double? = nil) -> OKLCH {
        OKLCH(
            lightness: min(max(lightness ?? self.lightness, 0), 1),
            chroma: max(chroma ?? self.chroma, 0),
            hue: hue
        )
    }

    /// The nearest sRGB colour: chroma is reduced, by bisection, until the colour is inside the gamut.
    var srgb: SRGBColor {
        if linear.isInGamut() {
            return linear.srgb
        }
        var inside = 0.0
        var outside = chroma
        for _ in 0..<20 {
            let middle = (inside + outside) / 2
            if with(chroma: middle).linear.isInGamut() {
                inside = middle
            } else {
                outside = middle
            }
        }
        return with(chroma: inside).linear.srgb
    }

    /// The colour at the lightness nearest this one's, lighter or darker, that reaches `ratio` against every one of
    /// `backgrounds`; when no lightness does, the one whose lowest contrast against them is highest. Hue and chroma
    /// are kept (chroma only shrinks where the gamut requires it).
    ///
    /// ``ReadableLuminances`` knows exactly which luminances read: below every background, above every one, or in a
    /// gap between two. Luminance grows with lightness, so the search takes the nearest such range on each side,
    /// bisects lightness between a colour inside it and this one for its near edge, and keeps the nearer edge.
    func adjusted(toReach ratio: Double, against backgrounds: [SRGBColor]) -> SRGBColor {
        let start = srgb
        if start.reaches(ratio, against: backgrounds) {
            return start
        }
        let readable = ReadableLuminances(reaching: ratio, against: backgrounds)
        let luminance = start.relativeLuminance
        let edges = [readable.nearest(below: luminance), readable.nearest(above: luminance)]
            .compactMap { $0 }
            .compactMap { edge(of: $0, reaching: ratio, against: backgrounds) }
        guard let nearest = edges.min(by: { abs($0 - lightness) < abs($1 - lightness) }) else {
            return mostContrasting(against: backgrounds)
        }
        return with(lightness: nearest).srgb
    }

    /// The lightness at the edge of `range` nearest this colour's own: bisection between a lightness inside the range,
    /// whose colour reads, and this colour's, which doesn't. `nil` when no colour of this hue lands in the range once
    /// rounded to 8 bits.
    private func edge(
        of range: ClosedRange<Double>,
        reaching ratio: Double,
        against backgrounds: [SRGBColor]
    ) -> Double? {
        guard var reading = lightness(inside: range, reaching: ratio, against: backgrounds) else {
            return nil
        }
        var failing = lightness
        for _ in 0..<24 {
            let middle = (reading + failing) / 2
            if with(lightness: middle).srgb.reaches(ratio, against: backgrounds) {
                reading = middle
            } else {
                failing = middle
            }
        }
        return reading
    }

    /// A lightness inside `range` whose colour reads: black's or white's when the range reaches that end, otherwise one
    /// beside the range's middle, the luminance farthest from the backgrounds on either side.
    private func lightness(
        inside range: ClosedRange<Double>,
        reaching ratio: Double,
        against backgrounds: [SRGBColor]
    ) -> Double? {
        let candidates: [Double]
        if range.lowerBound <= 0 {
            candidates = [0]
        } else if range.upperBound >= 1 {
            candidates = [1]
        } else {
            let around = lightnesses(around: ReadableLuminances.middle(of: range))
            candidates = [around.darker, around.lighter]
        }
        return candidates.first { with(lightness: $0).srgb.reaches(ratio, against: backgrounds) }
    }

    /// The colour of this hue whose lowest contrast against `backgrounds` is highest, for when none reaches the ratio
    /// asked for.
    private func mostContrasting(against backgrounds: [SRGBColor]) -> SRGBColor {
        let around = lightnesses(around: ReadableLuminances.mostContrasting(against: backgrounds))
        let candidates = [with(lightness: around.darker).srgb, with(lightness: around.lighter).srgb]
        return candidates.max {
            $0.lowestContrast(against: backgrounds) < $1.lowestContrast(against: backgrounds)
        } ?? srgb
    }

    /// The two lightnesses of this hue either side of `luminance`, a 24th halving apart: the darker one's colour is
    /// below it, the lighter one's at or above it.
    private func lightnesses(around luminance: Double) -> (darker: Double, lighter: Double) {
        var darker = 0.0
        var lighter = 1.0
        for _ in 0..<24 {
            let middle = (darker + lighter) / 2
            if with(lightness: middle).srgb.relativeLuminance < luminance {
                darker = middle
            } else {
                lighter = middle
            }
        }
        return (darker, lighter)
    }

    /// The colour in linear sRGB, which may be outside the gamut: OKLab from chroma and hue, the cone responses
    /// from OKLab, then linear sRGB from the cubed responses.
    private var linear: LinearRGB {
        let labA = chroma * cos(hue)
        let labB = chroma * sin(hue)
        let long = pow(lightness + 0.3963377774 * labA + 0.2158037573 * labB, 3)
        let medium = pow(lightness - 0.1055613458 * labA - 0.0638541728 * labB, 3)
        let short = pow(lightness - 0.0894841775 * labA - 1.2914855480 * labB, 3)
        return LinearRGB(
            red: 4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
            green: -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
            blue: -0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short
        )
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
