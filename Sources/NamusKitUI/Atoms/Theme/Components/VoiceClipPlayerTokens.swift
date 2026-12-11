import SwiftUI

/// Values that change how voice clip players look: the size of the speaker's avatar and the space between the
/// player's parts. ``VoiceClipPlayer`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.voiceClipPlayer, VoiceClipPlayerTokens(avatarSize: .small))
/// ```
///
/// The player's colours are its parts': the waveform's accent and marks, the button's style, the chip's surface, which
/// the theme's checks cover (``Theme/verify(overrides:)``). Whatever the values, its controls take taps over at least
/// ``HitArea/minimumSize``.
public struct VoiceClipPlayerTokens: Sendable, Hashable {
    /// The size of the speaker's avatar, when the player shows one. Nil: ``Avatar/Size/medium``.
    public var avatarSize: Avatar.Size?
    /// The space between the button, the waveform and the time. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates voice clip player tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the speaker's avatar.
    ///   - spacing: The space between the button, the waveform and the time.
    public init(avatarSize: Avatar.Size? = nil, spacing: CGFloat? = nil) {
        self.avatarSize = avatarSize
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: VoiceClipPlayerTokens) -> VoiceClipPlayerTokens {
        VoiceClipPlayerTokens(avatarSize: overrides.avatarSize ?? avatarSize, spacing: overrides.spacing ?? spacing)
    }

    /// The avatar's size.
    var resolvedAvatarSize: Avatar.Size {
        avatarSize ?? .medium
    }

    /// The space between the player's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.small, in: theme)
    }
}
