import Foundation

/// The luminances at which a colour reaches a contrast ratio against every one of a set of backgrounds.
///
/// WCAG's contrast depends only on luminance: a colour of luminance `y` reaches `ratio` against a background of
/// luminance `b` when `y + 0.05 ≥ ratio × (b + 0.05)` (lighter than it) or `y + 0.05 ≤ (b + 0.05) / ratio` (darker).
/// Against several backgrounds, the luminances that reach it against all of them lie below the darkest, above the
/// lightest, or in a gap between two neighbours wide enough to hold the ratio on both sides. The ranges are exact, so
/// a narrow gap, such as the one between black and white at 4.5:1, is never stepped over.
struct ReadableLuminances {
    /// The ranges of luminance that read, from darkest to lightest, without overlaps.
    let ranges: [ClosedRange<Double>]

    /// The luminances that reach `ratio` against every one of `backgrounds`; all of them when there are none.
    init(reaching ratio: Double, against backgrounds: [SRGBColor]) {
        let luminances = backgrounds.map(\.relativeLuminance).sorted()
        guard let darkest = luminances.first, let lightest = luminances.last else {
            ranges = [0...1]
            return
        }
        // Comparisons written so that a ratio that isn't a number leaves no range rather than an invalid one.
        func range(_ lower: Double, _ upper: Double) -> ClosedRange<Double>? {
            let lower = max(lower, 0)
            let upper = min(upper, 1)
            return lower <= upper ? lower...upper : nil
        }
        let belowDarkest = range(0, (darkest + 0.05) / ratio - 0.05)
        let gaps = zip(luminances, luminances.dropFirst()).map { darker, lighter in
            range(ratio * (darker + 0.05) - 0.05, (lighter + 0.05) / ratio - 0.05)
        }
        let aboveLightest = range(ratio * (lightest + 0.05) - 0.05, 1)
        ranges = ([belowDarkest] + gaps + [aboveLightest]).compactMap { $0 }
    }

    /// The range nearest below `luminance`, or the one holding it.
    func nearest(below luminance: Double) -> ClosedRange<Double>? {
        ranges.last { $0.lowerBound < luminance }
    }

    /// The range nearest above `luminance`, or the one holding it.
    func nearest(above luminance: Double) -> ClosedRange<Double>? {
        ranges.first { $0.upperBound > luminance }
    }

    /// The middle of `range` by contrast: the luminance whose contrast with both ends is the same.
    static func middle(of range: ClosedRange<Double>) -> Double {
        ((range.lowerBound + 0.05) * (range.upperBound + 0.05)).squareRoot() - 0.05
    }

    /// The luminance whose lowest contrast against `backgrounds` is highest: black's, white's, or the middle between
    /// two neighbouring backgrounds, whichever does best.
    static func mostContrasting(against backgrounds: [SRGBColor]) -> Double {
        let luminances = backgrounds.map(\.relativeLuminance).sorted()
        let middles = zip(luminances, luminances.dropFirst()).map { middle(of: $0...$1) }
        func lowestContrast(_ luminance: Double) -> Double {
            luminances.map { (max($0, luminance) + 0.05) / (min($0, luminance) + 0.05) }.min() ?? .infinity
        }
        return ([0, 1] + middles).max { lowestContrast($0) < lowestContrast($1) } ?? 0
    }
}
