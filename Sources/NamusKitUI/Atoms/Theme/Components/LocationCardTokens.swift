import SwiftUI

/// Values that change how a shared location's card spaces its parts: the map, the place's words, where a live location
/// stands and Stop Sharing. ``LocationCard`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.locationCard, LocationCardTokens(spacing: 12))
/// ```
public struct LocationCardTokens: Sendable, Hashable {
    /// The space between the card's parts. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates location card tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the card's parts.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: LocationCardTokens) -> LocationCardTokens {
        LocationCardTokens(spacing: overrides.spacing ?? spacing)
    }
}
