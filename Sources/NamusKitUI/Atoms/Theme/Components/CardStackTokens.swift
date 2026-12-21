import SwiftUI

/// Values that change how a deck of cards is laid out: how far in from the card's edges the stamp shows as a drag
/// arms. ``CardStack`` draws with them; each card takes the theme's card surface, and each stamp its own look.
///
/// Every value is optional: nil keeps the theme's own, worked out where the deck is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// Discover()
///     .componentTokens(\.cardStack, CardStackTokens(stampPadding: 24))
/// ```
public struct CardStackTokens: Sendable, Hashable {
    /// How far in from the card's edges a stamp shows. Nil: the theme's large space.
    public var stampPadding: CGFloat?

    /// Creates card stack tokens; a value left out keeps the theme's.
    ///
    /// - Parameter stampPadding: How far in from the card's edges a stamp shows.
    public init(stampPadding: CGFloat? = nil) {
        self.stampPadding = stampPadding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CardStackTokens) -> CardStackTokens {
        CardStackTokens(stampPadding: overrides.stampPadding ?? stampPadding)
    }
}
