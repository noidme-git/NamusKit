import SwiftUI

/// Values that change how timestamp lines look: the space between their marks and the role of their words.
/// ``TimestampLine`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.timestampLine, TimestampLineTokens(spacing: 2))
/// ```
///
/// A line over media takes the colours of the theme's surface over media, which the theme's checks cover
/// (``Theme/verify(overrides:)``); the tokens never set a colour.
public struct TimestampLineTokens: Sendable, Hashable {
    /// The space between the flags, the time and the delivery mark. Nil: the theme's extra-extra-small space.
    public var spacing: CGFloat?
    /// The role the time and "Edited" are drawn in, for its weight. Nil: ``TextRole/caption``.
    public var textRole: TextRole?

    /// Creates timestamp line tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the flags, the time and the delivery mark.
    ///   - textRole: The role the time and "Edited" are drawn in.
    public init(spacing: CGFloat? = nil, textRole: TextRole? = nil) {
        self.spacing = spacing
        self.textRole = textRole
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: TimestampLineTokens) -> TimestampLineTokens {
        TimestampLineTokens(spacing: overrides.spacing ?? spacing, textRole: overrides.textRole ?? textRole)
    }

    /// The space between the line's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xxSmall, in: theme)
    }

    /// The role the words are drawn in.
    var resolvedTextRole: TextRole {
        textRole ?? .caption
    }
}
