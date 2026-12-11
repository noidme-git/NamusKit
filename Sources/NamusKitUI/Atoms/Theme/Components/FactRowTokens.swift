import SwiftUI

/// Values that change how fact rows look: the roles of their label, their value and an emphasised value such as a
/// total, and the space between label and value. ``FactRow`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// PriceBreakdown()
///     .componentTokens(\.factRow, FactRowTokens(emphasizedTextRole: .price))
/// ```
public struct FactRowTokens: Sendable, Hashable {
    /// The role the label is drawn in. Nil: ``TextRole/secondary``.
    public var labelTextRole: TextRole?
    /// The role the value is drawn in. Nil: ``TextRole/body``.
    public var valueTextRole: TextRole?
    /// The role an emphasised row's label and value are drawn in, such as a total's. Nil: ``TextRole/emphasis``.
    public var emphasizedTextRole: TextRole?
    /// The space between the label and the value. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates fact row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - labelTextRole: The role the label is drawn in.
    ///   - valueTextRole: The role the value is drawn in.
    ///   - emphasizedTextRole: The role an emphasised row's label and value are drawn in.
    ///   - spacing: The space between the label and the value.
    public init(
        labelTextRole: TextRole? = nil,
        valueTextRole: TextRole? = nil,
        emphasizedTextRole: TextRole? = nil,
        spacing: CGFloat? = nil
    ) {
        self.labelTextRole = labelTextRole
        self.valueTextRole = valueTextRole
        self.emphasizedTextRole = emphasizedTextRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FactRowTokens) -> FactRowTokens {
        FactRowTokens(
            labelTextRole: overrides.labelTextRole ?? labelTextRole,
            valueTextRole: overrides.valueTextRole ?? valueTextRole,
            emphasizedTextRole: overrides.emphasizedTextRole ?? emphasizedTextRole,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The roles of the label and the value, emphasised or not.
    func roles(isEmphasized: Bool) -> (label: TextRole, value: TextRole) {
        if isEmphasized {
            let role = emphasizedTextRole ?? .emphasis
            return (role, role)
        }
        return (labelTextRole ?? .secondary, valueTextRole ?? .body)
    }

    /// The space between the label and the value in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.medium, in: theme)
    }
}
