import SwiftUI

/// Values that change how swipe action bars look: the space between their buttons, how large the buttons are, and the
/// space between a button and the ring round it while a timed effect runs. ``SwipeActionBar`` draws with them; its
/// buttons take the rest of their look from ``IconButtonTokens``, and the ring its width from the button's, so it rings
/// the button at every size the button takes.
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
    /// The space between a button and the inside of the ring round it while a timed effect runs. Nil: the theme's
    /// extra-extra-small space.
    public var ringGap: CGFloat?

    /// Creates swipe action bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between two buttons.
    ///   - controlSize: The control size of the quieter buttons.
    ///   - emphasizedControlSize: The control size of the pass and like buttons.
    ///   - ringGap: The space between a button and the ring round it.
    public init(
        spacing: CGFloat? = nil,
        controlSize: ControlSize? = nil,
        emphasizedControlSize: ControlSize? = nil,
        ringGap: CGFloat? = nil
    ) {
        self.spacing = spacing
        self.controlSize = controlSize
        self.emphasizedControlSize = emphasizedControlSize
        self.ringGap = ringGap
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SwipeActionBarTokens) -> SwipeActionBarTokens {
        SwipeActionBarTokens(
            spacing: overrides.spacing ?? spacing,
            controlSize: overrides.controlSize ?? controlSize,
            emphasizedControlSize: overrides.emphasizedControlSize ?? emphasizedControlSize,
            ringGap: overrides.ringGap ?? ringGap
        )
    }

    /// The space between a button and the ring round it in `theme`.
    func ringGap(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(ringGap, in: theme, standard: theme.spacing.xxSmall)
    }
}
