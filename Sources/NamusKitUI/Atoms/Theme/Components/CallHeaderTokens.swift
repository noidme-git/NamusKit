import SwiftUI

/// Values that change how call headers look: the size of the avatar, the role of the name, and the space between
/// them. ``CallHeader`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// CallScreen()
///     .componentTokens(\.callHeader, CallHeaderTokens(avatarSize: .large, nameTextRole: .title))
/// ```
///
/// The header's colours are the theme's text colours, which its checks cover (``Theme/verify(overrides:)``).
public struct CallHeaderTokens: Sendable, Hashable {
    /// The size of the avatar. Nil: ``Avatar/Size/extraLarge``.
    public var avatarSize: Avatar.Size?
    /// The role the name is drawn in. Nil: ``TextRole/display``.
    public var nameTextRole: TextRole?
    /// The space between the avatar, the name and the status. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates call header tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the avatar.
    ///   - nameTextRole: The role the name is drawn in.
    ///   - spacing: The space between the avatar, the name and the status.
    public init(avatarSize: Avatar.Size? = nil, nameTextRole: TextRole? = nil, spacing: CGFloat? = nil) {
        self.avatarSize = avatarSize
        self.nameTextRole = nameTextRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CallHeaderTokens) -> CallHeaderTokens {
        CallHeaderTokens(
            avatarSize: overrides.avatarSize ?? avatarSize,
            nameTextRole: overrides.nameTextRole ?? nameTextRole,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The avatar's size.
    var resolvedAvatarSize: Avatar.Size {
        avatarSize ?? .extraLarge
    }

    /// The role the name is drawn in.
    var resolvedNameTextRole: TextRole {
        nameTextRole ?? .display
    }

    /// The space between the header's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.small, in: theme)
    }
}
