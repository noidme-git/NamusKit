import SwiftUI

/// Values that change how a person's tile in a call looks: the inset of the name and marks along its bottom, and the
/// size of the avatar shown while their video is off. ``ParticipantTile`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The inset is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// CallScreen()
///     .componentTokens(\.participantTile, ParticipantTileTokens(avatarSize: .extraLarge))
/// ```
public struct ParticipantTileTokens: Sendable, Hashable {
    /// The inset of the name and the marks from the tile's edges. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The size of the avatar while the person's video is off. Nil: ``Avatar/Size/large``.
    public var avatarSize: Avatar.Size?

    /// Creates participant tile tokens; a value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The inset of the name and the marks from the tile's edges.
    ///   - avatarSize: The size of the avatar while the person's video is off.
    public init(padding: CGFloat? = nil, avatarSize: Avatar.Size? = nil) {
        self.padding = padding
        self.avatarSize = avatarSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ParticipantTileTokens) -> ParticipantTileTokens {
        ParticipantTileTokens(padding: overrides.padding ?? padding, avatarSize: overrides.avatarSize ?? avatarSize)
    }
}
