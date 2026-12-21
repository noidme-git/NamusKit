import SwiftUI

/// Values that change how a request's row lays out: the space between its picture and its words, and between the
/// parts of each line, and the picture's size. ``RequestRow`` draws with them; its picture takes its look from
/// ``AvatarPresenceTokens``, and its buttons from the icon button's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// RequestsList()
///     .componentTokens(\.requestRow, RequestRowTokens(avatarSize: .medium))
/// ```
public struct RequestRowTokens: Sendable, Hashable {
    /// The space between the picture and the words, and between the parts of each line. Nil: the theme's medium space.
    public var spacing: CGFloat?
    /// The picture's size. Nil: ``Avatar/Size/large``.
    public var avatarSize: Avatar.Size?

    /// Creates request row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the picture and the words, and between the parts of each line.
    ///   - avatarSize: The picture's size.
    public init(spacing: CGFloat? = nil, avatarSize: Avatar.Size? = nil) {
        self.spacing = spacing
        self.avatarSize = avatarSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RequestRowTokens) -> RequestRowTokens {
        RequestRowTokens(
            spacing: overrides.spacing ?? spacing,
            avatarSize: overrides.avatarSize ?? avatarSize
        )
    }
}
