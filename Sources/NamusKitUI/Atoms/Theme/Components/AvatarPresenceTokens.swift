import SwiftUI

/// Values that change how an avatar's presence dot looks: its tone and the surface its cut-out ring is drawn in.
/// `presence(_:)` on ``Avatar`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the avatar is drawn.
///
/// ```swift
/// ConversationList()
///     .componentTokens(\.avatarPresence, AvatarPresenceTokens(ring: .card))
/// ```
///
/// Colours are tones and surface roles, never colours, so the theme's checks cover them
/// (``Theme/verify(overrides:)``).
public struct AvatarPresenceTokens: Sendable, Hashable {
    /// The tone of the dot. Nil: success.
    public var tone: Tone?
    /// The surface the ring that cuts the dot out of the avatar is drawn in: the one the avatar sits on. Nil: the
    /// screen's background.
    public var ring: SurfaceRole?

    /// Creates presence dot tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the dot.
    ///   - ring: The surface the ring around the dot is drawn in.
    public init(tone: Tone? = nil, ring: SurfaceRole? = nil) {
        self.tone = tone
        self.ring = ring
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AvatarPresenceTokens) -> AvatarPresenceTokens {
        AvatarPresenceTokens(tone: overrides.tone ?? tone, ring: overrides.ring ?? ring)
    }
}
