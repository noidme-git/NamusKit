import SwiftUI

/// Values that change how a collection's card spaces its parts. ``CollectionCard`` draws with them; its card takes its
/// look from the theme's card surface, and its covers' corners from the card's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// WishlistsScreen()
///     .componentTokens(\.collectionCard, CollectionCardTokens(padding: 12))
/// ```
public struct CollectionCardTokens: Sendable, Hashable {
    /// The space between the card's edge and its words. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The space between its covers. Nil: the theme's extra-extra-small space.
    public var coverSpacing: CGFloat?

    /// Creates collection card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space between the card's edge and its words.
    ///   - coverSpacing: The space between its covers.
    public init(padding: CGFloat? = nil, coverSpacing: CGFloat? = nil) {
        self.padding = padding
        self.coverSpacing = coverSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CollectionCardTokens) -> CollectionCardTokens {
        CollectionCardTokens(
            padding: overrides.padding ?? padding,
            coverSpacing: overrides.coverSpacing ?? coverSpacing
        )
    }
}
