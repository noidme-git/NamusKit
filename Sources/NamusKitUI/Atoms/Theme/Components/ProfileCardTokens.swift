import SwiftUI

/// Values that change how a person's card looks: the padding around the details under the photos, and the space
/// between them. ``ProfileCard`` draws with them; its photos and their bars follow ``CarouselTokens``.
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

    /// Creates profile card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The padding around the details under the photos.
    ///   - spacing: The space between the details.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ProfileCardTokens) -> ProfileCardTokens {
        ProfileCardTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
