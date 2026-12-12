import SwiftUI

/// Values that change how feature rows look: the shape their icon is filled in and the text style it's sized by, the
/// roles of their title and detail, and the space between the icon and the words. ``FeatureRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// WhatsNewScreen()
///     .componentTokens(\.featureRow, FeatureRowTokens(iconShape: .circle))
/// ```
public struct FeatureRowTokens: Sendable, Hashable {
    /// The shape the icon is filled in. Nil: a rounded square.
    public var iconShape: IconTile.FillShape?
    /// The text style the icon is sized by, so it grows with the text. Nil: the title 2 style.
    public var iconTextStyle: Font.TextStyle?
    /// The role the title is drawn in. Nil: ``TextRole/headline``.
    public var titleTextRole: TextRole?
    /// The role the detail under the title is drawn in. Nil: ``TextRole/secondary``.
    public var detailTextRole: TextRole?
    /// The space between the icon and the words. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates feature row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - iconShape: The shape the icon is filled in.
    ///   - iconTextStyle: The text style the icon is sized by.
    ///   - titleTextRole: The role the title is drawn in.
    ///   - detailTextRole: The role the detail is drawn in.
    ///   - spacing: The space between the icon and the words.
    public init(
        iconShape: IconTile.FillShape? = nil,
        iconTextStyle: Font.TextStyle? = nil,
        titleTextRole: TextRole? = nil,
        detailTextRole: TextRole? = nil,
        spacing: CGFloat? = nil
    ) {
        self.iconShape = iconShape
        self.iconTextStyle = iconTextStyle
        self.titleTextRole = titleTextRole
        self.detailTextRole = detailTextRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FeatureRowTokens) -> FeatureRowTokens {
        FeatureRowTokens(
            iconShape: overrides.iconShape ?? iconShape,
            iconTextStyle: overrides.iconTextStyle ?? iconTextStyle,
            titleTextRole: overrides.titleTextRole ?? titleTextRole,
            detailTextRole: overrides.detailTextRole ?? detailTextRole,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The shape the icon is filled in.
    var resolvedIconShape: IconTile.FillShape {
        iconShape ?? .roundedSquare
    }

    /// The text style the icon is sized by.
    var resolvedIconTextStyle: Font.TextStyle {
        iconTextStyle ?? .title2
    }

    /// The roles of the title and the detail.
    var roles: (title: TextRole, detail: TextRole) {
        (titleTextRole ?? .headline, detailTextRole ?? .secondary)
    }

    /// The space between the icon and the words in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
