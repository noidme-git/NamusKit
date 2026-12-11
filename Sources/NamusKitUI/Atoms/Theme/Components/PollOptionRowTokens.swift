import SwiftUI

/// Values that change how poll option rows look: the tone of their bars and the space between their parts.
/// ``PollOptionRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// PollCard()
///     .componentTokens(\.pollOptionRow, PollOptionRowTokens(chosenTone: .success))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct PollOptionRowTokens: Sendable, Hashable {
    /// The tone of the bar of an option the person didn't choose. Nil: the accent.
    public var tone: Tone?
    /// The tone of the bar of the option the person chose. Nil: the accent.
    public var chosenTone: Tone?
    /// The space between the selection mark and the option. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates poll option row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the bar of an option the person didn't choose.
    ///   - chosenTone: The tone of the bar of the option the person chose.
    ///   - spacing: The space between the selection mark and the option.
    public init(tone: Tone? = nil, chosenTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.tone = tone
        self.chosenTone = chosenTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PollOptionRowTokens) -> PollOptionRowTokens {
        PollOptionRowTokens(
            tone: overrides.tone ?? tone,
            chosenTone: overrides.chosenTone ?? chosenTone,
            spacing: overrides.spacing ?? spacing
        )
    }
}
