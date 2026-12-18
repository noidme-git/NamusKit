import SwiftUI

/// Values that change how link previews look: the space around and between their parts, the shape of a full card's
/// picture, and the side of a compact card's thumbnail. ``LinkCard`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// Composer()
///     .componentTokens(\.linkCard, LinkCardTokens(thumbnailSide: 48))
/// ```
public struct LinkCardTokens: Sendable, Hashable {
    /// The space around the card's parts, inside its surface. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the picture, the title, the description and the host. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// A full card's picture's width divided by its height. Nil, zero or less: 2, twice as wide as tall.
    public var imageAspectRatio: CGFloat?
    /// The side of a compact card's thumbnail. Nil: the side of the theme's large controls.
    public var thumbnailSide: CGFloat?

    /// The picture's shape where the tokens set none: twice as wide as tall, as pages' previews are mostly drawn.
    static let standardImageAspectRatio: CGFloat = 2

    /// Creates link card tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the card's parts, inside its surface.
    ///   - spacing: The space between the picture, the title, the description and the host.
    ///   - imageAspectRatio: A full card's picture's width divided by its height.
    ///   - thumbnailSide: The side of a compact card's thumbnail.
    public init(
        padding: CGFloat? = nil,
        spacing: CGFloat? = nil,
        imageAspectRatio: CGFloat? = nil,
        thumbnailSide: CGFloat? = nil
    ) {
        self.padding = padding
        self.spacing = spacing
        self.imageAspectRatio = imageAspectRatio
        self.thumbnailSide = thumbnailSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: LinkCardTokens) -> LinkCardTokens {
        LinkCardTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            imageAspectRatio: overrides.imageAspectRatio ?? imageAspectRatio,
            thumbnailSide: overrides.thumbnailSide ?? thumbnailSide
        )
    }
}
