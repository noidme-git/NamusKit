import SwiftUI

/// Values that change how receipt rows look: the role of their label, the size of a member's face, and the space
/// between their parts. ``ReceiptRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// MessageInfo()
///     .componentTokens(\.receiptRow, ReceiptRowTokens(avatarSize: .medium))
/// ```
public struct ReceiptRowTokens: Sendable, Hashable {
    /// The role of the label: the status's word or the member's name. Nil: ``TextRole/body``.
    public var labelRole: TextRole?
    /// The size of a member's face. Nil: small.
    public var avatarSize: Avatar.Size?
    /// The space between the mark or the face, the label and the time. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates receipt row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - labelRole: The role of the label.
    ///   - avatarSize: The size of a member's face.
    ///   - spacing: The space between the mark or the face, the label and the time.
    public init(labelRole: TextRole? = nil, avatarSize: Avatar.Size? = nil, spacing: CGFloat? = nil) {
        self.labelRole = labelRole
        self.avatarSize = avatarSize
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ReceiptRowTokens) -> ReceiptRowTokens {
        ReceiptRowTokens(
            labelRole: overrides.labelRole ?? labelRole,
            avatarSize: overrides.avatarSize ?? avatarSize,
            spacing: overrides.spacing ?? spacing
        )
    }
}
