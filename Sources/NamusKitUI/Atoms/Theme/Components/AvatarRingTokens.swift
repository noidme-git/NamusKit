import SwiftUI

/// Values that change how the ring around an avatar looks: the space between the ring and the picture. `ring(_:)` on
/// ``Avatar`` draws with them; the ring's arcs are as thick as the theme's emphasized edge.
///
/// Every value is optional: nil keeps the theme's own, worked out where the avatar is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// UpdatesStrip()
///     .componentTokens(\.avatarRing, AvatarRingTokens(gap: 3))
/// ```
public struct AvatarRingTokens: Sendable, Hashable {
    /// The space between the ring and the picture inside it. Nil: the theme's extra-extra-small space.
    public var gap: CGFloat?

    /// Creates ring tokens; each value left out keeps the theme's.
    ///
    /// - Parameter gap: The space between the ring and the picture inside it.
    public init(gap: CGFloat? = nil) {
        self.gap = gap
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AvatarRingTokens) -> AvatarRingTokens {
        AvatarRingTokens(gap: overrides.gap ?? gap)
    }
}
