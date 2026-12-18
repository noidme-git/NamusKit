import SwiftUI

/// Values that change how the entries of a list of what happened lay out: the space between their parts, and how large
/// a thumbnail of what an entry is about shows. ``NotificationRow`` draws with them; its thumbnail takes its look
/// from ``LoadedImageTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ActivityList()
///     .componentTokens(\.notificationRow, NotificationRowTokens(thumbnailSide: 56))
/// ```
public struct NotificationRowTokens: Sendable, Hashable {
    /// The space between the leading content, the words, the thumbnail and the unread mark. Nil: the theme's small
    /// space.
    public var spacing: CGFloat?
    /// The side of the square thumbnail of what the entry is about. Nil: the theme's extra large control side.
    public var thumbnailSide: CGFloat?

    /// Creates notification row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the row's parts.
    ///   - thumbnailSide: The side of its thumbnail.
    public init(spacing: CGFloat? = nil, thumbnailSide: CGFloat? = nil) {
        self.spacing = spacing
        self.thumbnailSide = thumbnailSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: NotificationRowTokens) -> NotificationRowTokens {
        NotificationRowTokens(
            spacing: overrides.spacing ?? spacing,
            thumbnailSide: overrides.thumbnailSide ?? thumbnailSide
        )
    }
}
