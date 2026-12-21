import SwiftUI

/// Values that change how a person's card looks: the share of its height its photos keep, the padding around the
/// details under the photos, and the space between them. ``ProfileCard`` draws with them; its photos and their bars
/// follow ``CarouselTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// DiscoveryScreen()
///     .componentTokens(\.profileCard, ProfileCardTokens(padding: 20))
/// ```
public struct ProfileCardTokens: Sendable, Hashable {
    /// The padding around the details under the photos. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the details, such as the name and the highlights. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The least share of the card's height its photos keep, from 0 to 1: the details under them show as much as fits
    /// the rest, and only the name and age, which always show, take more where even they don't fit. Nil: three fifths.
    public var photoShare: CGFloat?

    /// Creates profile card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The padding around the details under the photos.
    ///   - spacing: The space between the details.
    ///   - photoShare: The least share of the card's height its photos keep, from 0 to 1.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil, photoShare: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
        self.photoShare = photoShare
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ProfileCardTokens) -> ProfileCardTokens {
        ProfileCardTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            photoShare: overrides.photoShare ?? photoShare
        )
    }

    /// The standard share of the card's height its photos keep: three fifths, so the photos lead the card and the
    /// details under them give way first.
    static let standardPhotoShare: CGFloat = 3.0 / 5
}
