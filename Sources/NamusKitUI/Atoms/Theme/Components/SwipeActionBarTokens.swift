import SwiftUI

/// Values that change how swipe action bars look: the space between their buttons, and how large the buttons are.
/// ``SwipeActionBar`` draws with them; its buttons take the rest of their look from ``IconButtonTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the bar is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// CardDeck()
///     .componentTokens(\.swipeActionBar, SwipeActionBarTokens(emphasizedControlSize: .extraLarge))
/// ```
public struct SwipeActionBarTokens: Sendable, Hashable {
    /// The space between two buttons. Nil: the theme's large space.
    public var spacing: CGFloat?
    /// The control size of the quieter buttons: undo, highlight, boost and the app's own. Nil: regular.
    public var controlSize: ControlSize?
    /// The control size of the two buttons that decide, pass and like. Nil: large.
    public var emphasizedControlSize: ControlSize?

    /// Creates swipe action bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between two buttons.
    ///   - controlSize: The control size of the quieter buttons.
    ///   - emphasizedControlSize: The control size of the pass and like buttons.
    public init(spacing: CGFloat? = nil, controlSize: ControlSize? = nil, emphasizedControlSize: ControlSize? = nil) {
        self.spacing = spacing
        self.controlSize = controlSize
        self.emphasizedControlSize = emphasizedControlSize
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SwipeActionBarTokens) -> SwipeActionBarTokens {
        SwipeActionBarTokens(
            spacing: overrides.spacing ?? spacing,
            controlSize: overrides.controlSize ?? controlSize,
            emphasizedControlSize: overrides.emphasizedControlSize ?? emphasizedControlSize
        )
    }
}
