import SwiftUI

/// Values that change how a strip of photos and videos under a heading sizes and spaces its pictures.
/// ``ThumbnailStrip`` draws with them; its heading follows the section header's tokens, and its pictures' corners the
/// loaded image's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the strip is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ContactInfoScreen()
///     .componentTokens(\.thumbnailStrip, ThumbnailStripTokens(side: 72))
/// ```
public struct ThumbnailStripTokens: Sendable, Hashable {
    /// The side of each square picture, never under the minimum tap area. Nil: the theme's large control's side.
    public var side: CGFloat?
    /// The space between pictures. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates thumbnail strip tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - side: The side of each picture.
    ///   - spacing: The space between pictures.
    public init(side: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.side = side
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ThumbnailStripTokens) -> ThumbnailStripTokens {
        ThumbnailStripTokens(side: overrides.side ?? side, spacing: overrides.spacing ?? spacing)
    }
}
