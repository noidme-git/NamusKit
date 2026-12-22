import SwiftUI

/// Values that change how gated content looks: the role of its message, the space inside its card and between the
/// content, its message and the way forward. ``GatedContent`` draws with them; its card is the theme's
/// ``SurfaceRole/card``.
///
/// Every value is optional: nil keeps the theme's own, worked out where it's drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ProfileScreen()
///     .componentTokens(\.gatedContent, GatedContentTokens(spacing: 16))
/// ```
public struct GatedContentTokens: Sendable, Hashable {
    /// The role the message saying why the content is hidden is drawn in, its lock with it. Nil:
    /// ``TextRole/secondary``.
    public var messageTextRole: TextRole?
    /// The space inside the card, around the content and its action. Nil: the theme's medium space on every side.
    public var padding: Theme.ControlPadding?
    /// The space between the content, its message and its action. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates gated content tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - messageTextRole: The role the message is drawn in.
    ///   - padding: The space inside the card.
    ///   - spacing: The space between the content, its message and its action.
    public init(messageTextRole: TextRole? = nil, padding: Theme.ControlPadding? = nil, spacing: CGFloat? = nil) {
        self.messageTextRole = messageTextRole
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: GatedContentTokens) -> GatedContentTokens {
        GatedContentTokens(
            messageTextRole: overrides.messageTextRole ?? messageTextRole,
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The role the message is drawn in.
    var resolvedMessageTextRole: TextRole {
        messageTextRole ?? .secondary
    }

    /// The space inside the card in `theme`.
    func padding(in theme: ResolvedTheme) -> Theme.ControlPadding {
        TokenSafety.padding(
            padding.map { theme.density.padding($0) }
                ?? Theme.ControlPadding(vertical: theme.spacing.medium, horizontal: theme.spacing.medium)
        )
    }

    /// The space between the content and its action in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
