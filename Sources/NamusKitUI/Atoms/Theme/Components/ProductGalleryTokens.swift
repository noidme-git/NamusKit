import SwiftUI

/// Values that change how a product's gallery is laid out: the space between its pages and its strip of small
/// pictures, and the strip's pictures' side and spacing. ``ProductGallery`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the gallery is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductPage()
///     .componentTokens(\.productGallery, ProductGalleryTokens(thumbnailSide: 64))
/// ```
public struct ProductGalleryTokens: Sendable, Hashable {
    /// The space between the pages and the strip. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The side of each small picture in the strip. Nil: the side of the theme's large controls. Either way it's never
    /// drawn under ``HitArea/minimumSize``, since each picture is a button.
    public var thumbnailSide: CGFloat?
    /// The space between the small pictures. Nil: the theme's extra-small space.
    public var thumbnailSpacing: CGFloat?

    /// Creates gallery tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the pages and the strip.
    ///   - thumbnailSide: The side of each small picture in the strip.
    ///   - thumbnailSpacing: The space between the small pictures.
    public init(spacing: CGFloat? = nil, thumbnailSide: CGFloat? = nil, thumbnailSpacing: CGFloat? = nil) {
        self.spacing = spacing
        self.thumbnailSide = thumbnailSide
        self.thumbnailSpacing = thumbnailSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ProductGalleryTokens) -> ProductGalleryTokens {
        ProductGalleryTokens(
            spacing: overrides.spacing ?? spacing,
            thumbnailSide: overrides.thumbnailSide ?? thumbnailSide,
            thumbnailSpacing: overrides.thumbnailSpacing ?? thumbnailSpacing
        )
    }
}
