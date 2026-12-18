import SwiftUI

/// Values that change how a review's row is laid out: the space between its parts, and its photos' side and spacing.
/// ``ReviewRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ReviewsPage()
///     .componentTokens(\.reviewRow, ReviewRowTokens(photoSide: 72))
/// ```
public struct ReviewRowTokens: Sendable, Hashable {
    /// The space between the row's parts: its heading, its words, its photos and its buttons. Nil: the theme's small
    /// space.
    public var spacing: CGFloat?
    /// The side of each of its photos. Nil: the side of the theme's large controls. Either way it's never drawn under
    /// ``HitArea/minimumSize``, since each photo is a button.
    public var photoSide: CGFloat?
    /// The space between its photos. Nil: the theme's extra-small space.
    public var photoSpacing: CGFloat?

    /// Creates review row tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the row's parts.
    ///   - photoSide: The side of each of its photos.
    ///   - photoSpacing: The space between its photos.
    public init(spacing: CGFloat? = nil, photoSide: CGFloat? = nil, photoSpacing: CGFloat? = nil) {
        self.spacing = spacing
        self.photoSide = photoSide
        self.photoSpacing = photoSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ReviewRowTokens) -> ReviewRowTokens {
        ReviewRowTokens(
            spacing: overrides.spacing ?? spacing,
            photoSide: overrides.photoSide ?? photoSide,
            photoSpacing: overrides.photoSpacing ?? photoSpacing
        )
    }
}
