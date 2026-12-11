import SwiftUI

/// Values that change how form fields look: the roles of their label and of the help, error and counter under the
/// input, and the space between those parts. ``FormField`` draws with them; its input's surface is the theme's
/// ``SurfaceRole/field``.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it. An error is always drawn in the danger role, with its symbol, so it never changes with
/// the tokens.
///
/// ```swift
/// ProfileForm()
///     .componentTokens(\.formField, FormFieldTokens(labelTextRole: .secondary))
/// ```
public struct FormFieldTokens: Sendable, Hashable {
    /// The role the label above the input is drawn in. Nil: ``TextRole/label``.
    public var labelTextRole: TextRole?
    /// The role the help and the counter under the input are drawn in. Nil: ``TextRole/footnote``.
    public var helpTextRole: TextRole?
    /// The space between the label, the input and what's under it. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates form field tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - labelTextRole: The role the label is drawn in.
    ///   - helpTextRole: The role the help and the counter are drawn in.
    ///   - spacing: The space between the label, the input and what's under it.
    public init(labelTextRole: TextRole? = nil, helpTextRole: TextRole? = nil, spacing: CGFloat? = nil) {
        self.labelTextRole = labelTextRole
        self.helpTextRole = helpTextRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FormFieldTokens) -> FormFieldTokens {
        FormFieldTokens(
            labelTextRole: overrides.labelTextRole ?? labelTextRole,
            helpTextRole: overrides.helpTextRole ?? helpTextRole,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The role the label is drawn in.
    var resolvedLabelTextRole: TextRole {
        labelTextRole ?? .label
    }

    /// The role the help and the counter are drawn in.
    var resolvedHelpTextRole: TextRole {
        helpTextRole ?? .footnote
    }

    /// The space between the parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.xSmall)
    }
}
