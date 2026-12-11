import SwiftUI

/// Values that change how quota meters look: the tone of their bar while some are left, and once none are.
/// ``QuotaMeter`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the meter is drawn.
///
/// ```swift
/// LikesHeader()
///     .componentTokens(\.quotaMeter, QuotaMeterTokens(tone: .success))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct QuotaMeterTokens: Sendable, Hashable {
    /// The tone of the bar while some are left. Nil: the accent.
    public var tone: Tone?
    /// The tone of the bar and the words once none are left. Nil: warning.
    public var exhaustedTone: Tone?

    /// Creates quota meter tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the bar while some are left.
    ///   - exhaustedTone: The tone of the bar and the words once none are left.
    public init(tone: Tone? = nil, exhaustedTone: Tone? = nil) {
        self.tone = tone
        self.exhaustedTone = exhaustedTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: QuotaMeterTokens) -> QuotaMeterTokens {
        QuotaMeterTokens(tone: overrides.tone ?? tone, exhaustedTone: overrides.exhaustedTone ?? exhaustedTone)
    }
}
