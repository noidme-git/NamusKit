import SwiftUI

/// Values that change how a shelf fits its cards into its width: how much of the next card shows beside the whole
/// ones. ``Shelf`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The share is of a card's width, so it holds at every density
/// and text size.
///
/// ```swift
/// HomeScreen()
///     .componentTokens(\.shelf, ShelfTokens(peekShare: 0.4))
/// ```
public struct ShelfTokens: Sendable, Hashable {
    /// How much of the next card shows beside the whole ones, as a share of a card's width, from 0 to 1: the whole
    /// cards narrow to leave it room. Nil: a quarter, enough to see there's more without reading it.
    public var peekShare: CGFloat?

    /// Creates shelf tokens; a value left out keeps the theme's.
    ///
    /// - Parameter peekShare: How much of the next card shows, as a share of a card's width, from 0 to 1.
    public init(peekShare: CGFloat? = nil) {
        self.peekShare = peekShare
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ShelfTokens) -> ShelfTokens {
        ShelfTokens(peekShare: overrides.peekShare ?? peekShare)
    }

    /// The standard share of the next card that shows: a quarter.
    static let standardPeekShare: CGFloat = 0.25
}
