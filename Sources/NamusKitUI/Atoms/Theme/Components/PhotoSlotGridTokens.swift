import SwiftUI

/// Values that change how a grid of photo slots lays out its slots. ``PhotoSlotGrid`` draws with them; each photo
/// follows the loaded image's tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the grid is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProfileEditor()
///     .componentTokens(\.photoSlotGrid, PhotoSlotGridTokens(columns: 2, aspectRatio: 1))
/// ```
public struct PhotoSlotGridTokens: Sendable, Hashable {
    /// How many slots sit side by side, at least one; at accessibility text sizes, one. Nil: three.
    public var columns: Int?
    /// A slot's width over its height, above zero. Nil: three over four, a portrait photo.
    public var aspectRatio: CGFloat?
    /// The space between slots, across and down. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates photo slot grid tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - columns: How many slots sit side by side.
    ///   - aspectRatio: A slot's width over its height.
    ///   - spacing: The space between slots.
    public init(columns: Int? = nil, aspectRatio: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.columns = columns
        self.aspectRatio = aspectRatio
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PhotoSlotGridTokens) -> PhotoSlotGridTokens {
        PhotoSlotGridTokens(
            columns: overrides.columns ?? columns,
            aspectRatio: overrides.aspectRatio ?? aspectRatio,
            spacing: overrides.spacing ?? spacing
        )
    }
}
