import SwiftUI

/// Values that change how the bar above a composer looks while a message is being answered, edited or commented on:
/// the space around the quote and its close button. ``QuoteBar`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it. The quote itself draws with ``QuoteBlockTokens``.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.quoteBar, QuoteBarTokens(padding: 6))
/// ```
public struct QuoteBarTokens: Sendable, Hashable {
    /// The space around the quote and the close button, and between them. Nil: the theme's small space.
    public var padding: CGFloat?

    /// Creates quote bar tokens; a value left out keeps the theme's.
    ///
    /// - Parameter padding: The space around the quote and the close button, and between them.
    public init(padding: CGFloat? = nil) {
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: QuoteBarTokens) -> QuoteBarTokens {
        QuoteBarTokens(padding: overrides.padding ?? padding)
    }
}
