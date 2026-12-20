import SwiftUI

/// Values that change how the title of a conversation with one person looks: the size of their avatar and the space
/// beside it. ``PersonTitle`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.personTitle, PersonTitleTokens(avatarSize: .medium))
/// ```
public struct PersonTitleTokens: Sendable, Hashable {
    /// The size of the avatar. Nil: ``Avatar/Size/small``.
    public var avatarSize: Avatar.Size?
    /// The space between the avatar and the words. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates person title tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the avatar.
    ///   - spacing: The space between the avatar and the words.
    public init(avatarSize: Avatar.Size? = nil, spacing: CGFloat? = nil) {
        self.avatarSize = avatarSize
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PersonTitleTokens) -> PersonTitleTokens {
        PersonTitleTokens(avatarSize: overrides.avatarSize ?? avatarSize, spacing: overrides.spacing ?? spacing)
    }
}
