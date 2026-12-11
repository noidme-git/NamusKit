import SwiftUI

/// Values that change how call rows look: the size of the avatar, the tone a missed call is drawn in, and the space
/// between the row's parts. ``CallRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// CallsList()
///     .componentTokens(\.callRow, CallRowTokens(avatarSize: .large))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). A missed call
/// also shows a symbol of its own, so it never shows by colour alone, whatever the tone. Whatever the values, the row
/// and its info button take taps over at least ``HitArea/minimumSize``.
public struct CallRowTokens: Sendable, Hashable {
    /// The size of the avatar. Nil: ``Avatar/Size/medium``.
    public var avatarSize: Avatar.Size?
    /// The tone a missed call's name and symbol are drawn in. Nil: danger.
    public var missedTone: Tone?
    /// The space between the avatar, the words and the time. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates call row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the avatar.
    ///   - missedTone: The tone a missed call's name and symbol are drawn in.
    ///   - spacing: The space between the avatar, the words and the time.
    public init(avatarSize: Avatar.Size? = nil, missedTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.avatarSize = avatarSize
        self.missedTone = missedTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CallRowTokens) -> CallRowTokens {
        CallRowTokens(
            avatarSize: overrides.avatarSize ?? avatarSize,
            missedTone: overrides.missedTone ?? missedTone,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The avatar's size.
    var resolvedAvatarSize: Avatar.Size {
        avatarSize ?? .medium
    }

    /// The tone a missed call is drawn in.
    var resolvedMissedTone: Tone {
        missedTone ?? .danger
    }

    /// The space between the row's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.medium, in: theme)
    }
}
