import SwiftUI

/// Values that change how inline notices look: the space inside them and the role of their words.
/// ``InlineNotice`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The padding is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.inlineNotice, InlineNoticeTokens(textRole: .footnote))
/// ```
///
/// A notice's colours are its surface role's, the chip's or the surface over media, which the theme's checks cover
/// (``Theme/verify(overrides:)``). Whatever the values, its action takes taps over at least ``HitArea/minimumSize``.
public struct InlineNoticeTokens: Sendable, Hashable {
    /// The space inside the notice, around its words. Nil: the theme's extra-small space above and below and its
    /// small space at the sides.
    public var padding: Theme.ControlPadding?
    /// The role its words are drawn in. Nil: ``TextRole/caption``.
    public var textRole: TextRole?

    /// Creates inline notice tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space inside the notice, around its words.
    ///   - textRole: The role its words are drawn in.
    public init(padding: Theme.ControlPadding? = nil, textRole: TextRole? = nil) {
        self.padding = padding
        self.textRole = textRole
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: InlineNoticeTokens) -> InlineNoticeTokens {
        InlineNoticeTokens(padding: overrides.padding ?? padding, textRole: overrides.textRole ?? textRole)
    }

    /// The space inside the notice in `theme`.
    func padding(in theme: ResolvedTheme) -> Theme.ControlPadding {
        guard let padding else {
            return Theme.ControlPadding(vertical: theme.spacing.xSmall, horizontal: theme.spacing.small)
        }
        return TokenSafety.padding(Theme.ControlPadding(
            vertical: (padding.vertical * theme.density.scale).rounded(),
            horizontal: (padding.horizontal * theme.density.scale).rounded()
        ))
    }

    /// The role the words are drawn in.
    var resolvedTextRole: TextRole {
        textRole ?? .caption
    }
}
