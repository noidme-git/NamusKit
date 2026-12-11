import SwiftUI

/// Values that change how threshold notes look: the tone of their bar while the threshold is still ahead, and once
/// it's reached. ``ThresholdNote`` draws with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// CartScreen()
///     .componentTokens(\.thresholdNote, ThresholdNoteTokens(tone: .warning))
/// ```
///
/// The colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``). A reached
/// threshold shows a checkmark too, so it never shows by colour alone, whatever the tones.
public struct ThresholdNoteTokens: Sendable, Hashable {
    /// The tone of the bar while the threshold is still ahead. Nil: the accent.
    public var tone: Tone?
    /// The tone of the bar and the checkmark once the threshold is reached. Nil: success.
    public var reachedTone: Tone?

    /// Creates threshold note tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the bar while the threshold is still ahead.
    ///   - reachedTone: The tone of the bar and the checkmark once the threshold is reached.
    public init(tone: Tone? = nil, reachedTone: Tone? = nil) {
        self.tone = tone
        self.reachedTone = reachedTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ThresholdNoteTokens) -> ThresholdNoteTokens {
        ThresholdNoteTokens(tone: overrides.tone ?? tone, reachedTone: overrides.reachedTone ?? reachedTone)
    }

    /// The tone the bar is drawn in, below the threshold or at it.
    func resolvedTone(isReached: Bool) -> Tone {
        isReached ? reachedTone ?? .success : tone ?? .accent
    }
}
