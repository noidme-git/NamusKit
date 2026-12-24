import SwiftUI

/// Values that change how an avatar's presence dot looks: its tone and the surface of the cut-out around it.
/// `presence(_:)` on ``Avatar`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the avatar is drawn.
///
/// ```swift
/// ConversationList()
///     .componentTokens(\.avatarPresence, AvatarPresenceTokens(cutOutSurface: .card))
/// ```
///
/// Colours are tones and surface roles, never colours, so the theme's checks cover them
/// (``Theme/verify(overrides:)``).
public struct AvatarPresenceTokens: Sendable, Hashable {
    /// The tone of the dot. Nil: success.
    public var tone: Tone?
    /// The surface of the cut-out around the dot, which parts it from the picture: the one the avatar sits on; and of
    /// the ring that parts a conversation row's avatar from its subject's photo. Nil: the screen's background.
    public var cutOutSurface: SurfaceRole?

    /// Creates presence dot tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone of the dot.
    ///   - cutOutSurface: The surface of the cut-out around the dot.
    public init(tone: Tone? = nil, cutOutSurface: SurfaceRole? = nil) {
        self.tone = tone
        self.cutOutSurface = cutOutSurface
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AvatarPresenceTokens) -> AvatarPresenceTokens {
        AvatarPresenceTokens(
            tone: overrides.tone ?? tone,
            cutOutSurface: overrides.cutOutSurface ?? cutOutSurface
        )
    }
}
