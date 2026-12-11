import SwiftUI

/// Values that change how scale indicators look: the tone and size of their marker, the role of the words at their
/// ends, and the space between the line and the words. ``ScaleIndicator`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// ProductPage()
///     .componentTokens(\.scaleIndicator, ScaleIndicatorTokens(markerTone: .success))
/// ```
///
/// The marker's colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``); where
/// it sits says the value, so it never shows by colour alone.
public struct ScaleIndicatorTokens: Sendable, Hashable {
    /// The tone the marker is filled in. Nil: the accent.
    public var markerTone: Tone?
    /// How large the marker is. Nil: ``IndicatorDot/Size/large``.
    public var markerSize: IndicatorDot.Size?
    /// The role of the words at the ends and in the middle. Nil: ``TextRole/secondary``.
    public var labelTextRole: TextRole?
    /// The space between the line and the words under it. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates scale indicator tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - markerTone: The tone the marker is filled in.
    ///   - markerSize: How large the marker is.
    ///   - labelTextRole: The role of the words at the ends and in the middle.
    ///   - spacing: The space between the line and the words under it.
    public init(
        markerTone: Tone? = nil,
        markerSize: IndicatorDot.Size? = nil,
        labelTextRole: TextRole? = nil,
        spacing: CGFloat? = nil
    ) {
        self.markerTone = markerTone
        self.markerSize = markerSize
        self.labelTextRole = labelTextRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ScaleIndicatorTokens) -> ScaleIndicatorTokens {
        ScaleIndicatorTokens(
            markerTone: overrides.markerTone ?? markerTone,
            markerSize: overrides.markerSize ?? markerSize,
            labelTextRole: overrides.labelTextRole ?? labelTextRole,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The tone the marker is filled in.
    var resolvedMarkerTone: Tone {
        markerTone ?? .accent
    }

    /// How large the marker is.
    var resolvedMarkerSize: IndicatorDot.Size {
        markerSize ?? .large
    }

    /// The role of the words.
    var resolvedLabelTextRole: TextRole {
        labelTextRole ?? .secondary
    }

    /// The space between the line and the words in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.xSmall)
    }
}
