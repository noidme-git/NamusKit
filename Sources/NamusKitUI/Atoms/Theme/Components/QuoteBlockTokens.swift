import SwiftUI

/// Values that change how quotes look: the width of the bar in the quoted person's colour, the space between the bar,
/// the words and the thumbnail, and the thumbnail's side. ``QuoteBlock`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the quote is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.quoteBlock, QuoteBlockTokens(barWidth: 4))
/// ```
public struct QuoteBlockTokens: Sendable, Hashable {
    /// The width of the bar at the quote's leading edge. Nil: the theme's smallest space.
    public var barWidth: CGFloat?
    /// The space between the bar, the words and the thumbnail. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The side of the quoted item's thumbnail. Nil: the side of the theme's regular controls.
    public var thumbnailSide: CGFloat?

    /// Creates quote tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - barWidth: The width of the bar at the quote's leading edge.
    ///   - spacing: The space between the bar, the words and the thumbnail.
    ///   - thumbnailSide: The side of the quoted item's thumbnail.
    public init(barWidth: CGFloat? = nil, spacing: CGFloat? = nil, thumbnailSide: CGFloat? = nil) {
        self.barWidth = barWidth
        self.spacing = spacing
        self.thumbnailSide = thumbnailSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: QuoteBlockTokens) -> QuoteBlockTokens {
        QuoteBlockTokens(
            barWidth: overrides.barWidth ?? barWidth,
            spacing: overrides.spacing ?? spacing,
            thumbnailSide: overrides.thumbnailSide ?? thumbnailSide
        )
    }
}
