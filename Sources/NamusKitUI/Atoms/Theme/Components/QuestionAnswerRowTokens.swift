import SwiftUI

/// Values that change how a question's row lays out: the space between its parts. ``QuestionAnswerRow`` draws with
/// them; its badge, its words and its buttons take their look from their own tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ProductQuestions()
///     .componentTokens(\.questionAnswerRow, QuestionAnswerRowTokens(spacing: 12))
/// ```
public struct QuestionAnswerRowTokens: Sendable, Hashable {
    /// The space between the row's parts: its question, its answer, its count and its buttons. Nil: the theme's small
    /// space.
    public var spacing: CGFloat?

    /// Creates question row tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the row's parts.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: QuestionAnswerRowTokens) -> QuestionAnswerRowTokens {
        QuestionAnswerRowTokens(spacing: overrides.spacing ?? spacing)
    }
}
