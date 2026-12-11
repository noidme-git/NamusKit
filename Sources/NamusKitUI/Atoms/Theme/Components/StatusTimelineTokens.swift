import SwiftUI

/// Values that change how status timelines look: the role of their titles, the space between their rows, and how
/// their dates are written. ``StatusTimeline`` draws with them; its markers and lines are ``StepMarker`` and
/// ``StepConnector``.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// OrderTracking()
///     .componentTokens(\.statusTimeline, StatusTimelineTokens(dateStyle: .compact))
/// ```
public struct StatusTimelineTokens: Sendable, Hashable {
    /// The role each step's title is drawn in. Nil: ``TextRole/emphasis``.
    public var titleTextRole: TextRole?
    /// The space between one step's words and the next step's. Nil: the theme's medium space.
    public var spacing: CGFloat?
    /// How each step's date is written. Nil: ``TimestampText/Style/date``.
    public var dateStyle: TimestampText.Style?

    /// Creates status timeline tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - titleTextRole: The role each step's title is drawn in.
    ///   - spacing: The space between one step's words and the next step's.
    ///   - dateStyle: How each step's date is written.
    public init(titleTextRole: TextRole? = nil, spacing: CGFloat? = nil, dateStyle: TimestampText.Style? = nil) {
        self.titleTextRole = titleTextRole
        self.spacing = spacing
        self.dateStyle = dateStyle
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: StatusTimelineTokens) -> StatusTimelineTokens {
        StatusTimelineTokens(
            titleTextRole: overrides.titleTextRole ?? titleTextRole,
            spacing: overrides.spacing ?? spacing,
            dateStyle: overrides.dateStyle ?? dateStyle
        )
    }

    /// The role each step's title is drawn in.
    var resolvedTitleTextRole: TextRole {
        titleTextRole ?? .emphasis
    }

    /// How each step's date is written.
    var resolvedDateStyle: TimestampText.Style {
        dateStyle ?? .date
    }

    /// The space between one step's words and the next step's in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.medium, in: theme)
    }
}
