import SwiftUI

/// Values that change how a bundle picker draws its strip of photos: the side of each photo and the space between a
/// photo and the plus mark beside it. ``BundlePicker`` draws with them; its rows take their look from
/// ``SelectionMarkToggleStyle`` and its button from ``PrimaryButtonStyle``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the picker is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductPage()
///     .componentTokens(\.bundlePicker, BundlePickerTokens(imageSide: 72))
/// ```
public struct BundlePickerTokens: Sendable, Hashable {
    /// The side of each square photo in the strip. Nil: the diameter of the theme's large rings.
    public var imageSide: CGFloat?
    /// The space between a photo and the plus mark beside it, and between the strip's lines where it wraps. Nil: the
    /// theme's extra small space.
    public var spacing: CGFloat?

    /// Creates bundle picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - imageSide: The side of each square photo in the strip.
    ///   - spacing: The space between a photo and the plus mark beside it.
    public init(imageSide: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.imageSide = imageSide
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: BundlePickerTokens) -> BundlePickerTokens {
        BundlePickerTokens(imageSide: overrides.imageSide ?? imageSide, spacing: overrides.spacing ?? spacing)
    }
}
