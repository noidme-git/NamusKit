import SwiftUI

/// Values that change how action bars look: the space inside them, and between their summary and actions.
/// ``ActionBar`` draws with them; its surface is the theme's ``SurfaceRole/bar``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the bar is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutScreen()
///     .componentTokens(\.actionBar, ActionBarTokens(padding: Theme.ControlPadding(vertical: 12, horizontal: 20)))
/// ```
public struct ActionBarTokens: Sendable, Hashable {
    /// The space inside the bar, around its summary and actions. Nil: the theme's medium space above and below, and
    /// its large space at the sides.
    public var padding: Theme.ControlPadding?
    /// The space between the summary and the actions, and between the actions. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates action bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space inside the bar.
    ///   - spacing: The space between the summary and the actions.
    public init(padding: Theme.ControlPadding? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ActionBarTokens) -> ActionBarTokens {
        ActionBarTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
