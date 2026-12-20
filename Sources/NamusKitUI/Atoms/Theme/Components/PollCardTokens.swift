import SwiftUI

/// Values that change how a poll's card spaces its parts: the question, what may be chosen, the options and View
/// votes. ``PollCard`` draws with them; each option's row follows the poll option row's tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.pollCard, PollCardTokens(spacing: 12))
/// ```
public struct PollCardTokens: Sendable, Hashable {
    /// The space between the card's parts. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates poll card tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the card's parts.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PollCardTokens) -> PollCardTokens {
        PollCardTokens(spacing: overrides.spacing ?? spacing)
    }
}
