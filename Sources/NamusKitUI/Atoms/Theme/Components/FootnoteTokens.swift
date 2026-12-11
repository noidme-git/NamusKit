import SwiftUI

/// Values that change how footnotes look: the role of their line, and the space between the line and its "Learn
/// more" button. ``Footnote`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// SettingsScreen()
///     .componentTokens(\.footnote, FootnoteTokens(textRole: .caption))
/// ```
public struct FootnoteTokens: Sendable, Hashable {
    /// The role the line is drawn in. Nil: ``TextRole/footnote``.
    public var textRole: TextRole?
    /// The space between the line and its "Learn more" button, and inside the sheet. Nil: the theme's extra-small
    /// space.
    public var spacing: CGFloat?

    /// Creates footnote tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - textRole: The role the line is drawn in.
    ///   - spacing: The space between the line and its "Learn more" button.
    public init(textRole: TextRole? = nil, spacing: CGFloat? = nil) {
        self.textRole = textRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FootnoteTokens) -> FootnoteTokens {
        FootnoteTokens(textRole: overrides.textRole ?? textRole, spacing: overrides.spacing ?? spacing)
    }

    /// The role the line is drawn in.
    var resolvedTextRole: TextRole {
        textRole ?? .footnote
    }

    /// The space between the line and its button in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.xSmall)
    }
}
