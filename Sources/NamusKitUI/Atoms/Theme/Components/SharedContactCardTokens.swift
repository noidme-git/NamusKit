import SwiftUI

/// Values that change how shared contacts' cards look: the size of their avatar, and the space between the avatar and
/// the words. ``SharedContactCard`` draws with them; its buttons take their look from ``TextButtonStyle``.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.sharedContactCard, SharedContactCardTokens(avatarSize: .large))
/// ```
///
/// Whatever the values, the card and its buttons take taps over at least ``HitArea/minimumSize``.
public struct SharedContactCardTokens: Sendable, Hashable {
    /// The size of the avatar. Nil: ``Avatar/Size/medium``.
    public var avatarSize: Avatar.Size?
    /// The space between the avatar and the words. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates shared contact card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the avatar.
    ///   - spacing: The space between the avatar and the words.
    public init(avatarSize: Avatar.Size? = nil, spacing: CGFloat? = nil) {
        self.avatarSize = avatarSize
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SharedContactCardTokens) -> SharedContactCardTokens {
        SharedContactCardTokens(avatarSize: overrides.avatarSize ?? avatarSize, spacing: overrides.spacing ?? spacing)
    }

    /// The avatar's size.
    var resolvedAvatarSize: Avatar.Size {
        avatarSize ?? .medium
    }

    /// The space between the avatar and the words in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
