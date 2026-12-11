import SwiftUI

/// Values that change how typing indicators look: the size of the avatar beside them in a group, and the space inside
/// the bubble. ``TypingIndicator`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The padding is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// GroupConversation()
///     .componentTokens(\.typingIndicator, TypingIndicatorTokens(avatarSize: .medium))
/// ```
///
/// The bubble's colours are the incoming bubble's surface (``SurfaceRole/incomingBubble``), which the theme's checks
/// cover (``Theme/verify(overrides:)``).
public struct TypingIndicatorTokens: Sendable, Hashable {
    /// The size of the avatar beside the bubble, in a group. Nil: ``Avatar/Size/small``.
    public var avatarSize: Avatar.Size?
    /// The space inside the bubble, around the dots. Nil: the theme's medium space.
    public var padding: CGFloat?

    /// Creates typing indicator tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the avatar beside the bubble, in a group.
    ///   - padding: The space inside the bubble, around the dots.
    public init(avatarSize: Avatar.Size? = nil, padding: CGFloat? = nil) {
        self.avatarSize = avatarSize
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: TypingIndicatorTokens) -> TypingIndicatorTokens {
        TypingIndicatorTokens(avatarSize: overrides.avatarSize ?? avatarSize, padding: overrides.padding ?? padding)
    }

    /// The avatar's size.
    var resolvedAvatarSize: Avatar.Size {
        avatarSize ?? .small
    }

    /// The space inside the bubble in `theme`.
    func padding(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(padding, otherwise: theme.spacing.medium, in: theme)
    }
}
