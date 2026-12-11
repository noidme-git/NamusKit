import SwiftUI

/// How VoiceOver reads a share of something, such as how full a gauge is or how far a task has gone: as a whole
/// percentage, rounded down, in the reader's locale.
///
/// Rounded down, a share reads "100 percent" only when it's whole: a task 99.6% done, or a deal 99.6% claimed, never
/// sounds finished. The kit's gauge styles and its progress ring read their values through it.
enum PercentReading {
    /// How far below a whole percentage a share may fall from floating-point error and still count as it, so 0.29
    /// reads "29 percent", though 0.29 × 100 comes to 28.999….
    static let percentTolerance = 1e-9

    /// The share VoiceOver reads: `value` kept within 0 and 1, a value that isn't a number counting as 0, and rounded
    /// down to a whole percentage.
    static func spokenFraction(_ value: Double) -> Double {
        ((value.shownFraction ?? 0) * 100 + percentTolerance).rounded(.down) / 100
    }

    /// How VoiceOver reads `value`: a whole percentage, rounded down, written in the reader's locale.
    static func spokenValue(_ value: Double) -> ViewAccessibility.Words {
        .formatted(spokenFraction(value), format: .percent.precision(.fractionLength(0)))
    }

    /// How VoiceOver reads `value`, as a `Text` to read among other words: a whole percentage, rounded down, written in
    /// the locale of the view that shows it.
    static func spokenText(_ value: Double) -> Text {
        Text(spokenFraction(value), format: .percent.precision(.fractionLength(0)))
    }
}
