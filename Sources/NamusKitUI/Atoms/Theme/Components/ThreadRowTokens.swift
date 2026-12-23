import SwiftUI

/// Values that change how a conversation's row lays out: the space between its picture and its words, and between the
/// parts of each line, and the picture's size. ``ThreadRow`` draws with them; its picture takes its look from
/// ``AvatarPresenceTokens``, and its count from the badge's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// InboxList()
///     .componentTokens(\.threadRow, ThreadRowTokens(avatarSize: .medium))
/// ```
public struct ThreadRowTokens: Sendable, Hashable {
    /// The space between the picture and the words, and between the parts of each line. Nil: the theme's medium space.
    public var spacing: CGFloat?
    /// The picture's size: the avatar's, or the square a subject's photo and the avatar share. Nil:
    /// ``Avatar/Size/large``.
    public var avatarSize: Avatar.Size?

    /// Creates conversation row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the picture and the words, and between the parts of each line.
    ///   - avatarSize: The picture's size.
    public init(spacing: CGFloat? = nil, avatarSize: Avatar.Size? = nil) {
        self.spacing = spacing
        self.avatarSize = avatarSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ThreadRowTokens) -> ThreadRowTokens {
        ThreadRowTokens(
            spacing: overrides.spacing ?? spacing,
            avatarSize: overrides.avatarSize ?? avatarSize
        )
    }
}
