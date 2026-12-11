import SwiftUI

/// Values that change how section headers look: the role of their title, the tone of their action, and the space
/// between their parts. ``SectionHeader`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Storefront()
///     .componentTokens(\.sectionHeader, SectionHeaderTokens(titleTextRole: .title))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, the action takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring.
public struct SectionHeaderTokens: Sendable, Hashable {
    /// The role the title is drawn in. Nil: ``TextRole/headline``.
    public var titleTextRole: TextRole?
    /// The tone the action's words are drawn in. Nil: the accent.
    public var actionTone: Tone?
    /// The space between the title, with its count, and the action. Nil: the theme's small space. The count keeps the
    /// theme's extra-small space after the title, so it reads as the title's.
    public var spacing: CGFloat?

    /// Creates section header tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - titleTextRole: The role the title is drawn in.
    ///   - actionTone: The tone the action's words are drawn in.
    ///   - spacing: The space between the title, with its count, and the action.
    public init(titleTextRole: TextRole? = nil, actionTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.titleTextRole = titleTextRole
        self.actionTone = actionTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SectionHeaderTokens) -> SectionHeaderTokens {
        SectionHeaderTokens(
            titleTextRole: overrides.titleTextRole ?? titleTextRole,
            actionTone: overrides.actionTone ?? actionTone,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The role the title is drawn in.
    var resolvedTitleTextRole: TextRole {
        titleTextRole ?? .headline
    }

    /// The tone the action's words are drawn in.
    var resolvedActionTone: Tone {
        actionTone ?? .accent
    }

    /// The space between the title, with its count, and the action in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.small, in: theme)
    }
}
