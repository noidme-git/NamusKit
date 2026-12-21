import SwiftUI

/// Values that change how the card of a person's answer to a question looks: the tone of its heart while the answer
/// is liked. ``AnswerCard`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn.
///
/// ```swift
/// ProfileScreen()
///     .componentTokens(\.answerCard, AnswerCardTokens(likeTone: .danger))
/// ```
public struct AnswerCardTokens: Sendable, Hashable {
    /// The tone the heart is filled in while the answer is liked. Nil: the accent.
    public var likeTone: Tone?

    /// Creates answer card tokens; each value left out keeps the theme's.
    ///
    /// - Parameter likeTone: The tone the heart is filled in while the answer is liked.
    public init(likeTone: Tone? = nil) {
        self.likeTone = likeTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AnswerCardTokens) -> AnswerCardTokens {
        AnswerCardTokens(likeTone: overrides.likeTone ?? likeTone)
    }
}
