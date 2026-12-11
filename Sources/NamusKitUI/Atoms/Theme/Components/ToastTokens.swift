import SwiftUI

/// Values that change how toasts look: the space inside them and around them, how wide they grow, and the tone of
/// their action.
/// ``Toast`` draws with them, on the theme's ``SurfaceRole/floatingControl`` surface.
///
/// Every value is optional: nil keeps the theme's own, worked out where the toast is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ContentView()
///     .componentTokens(\.toast, ToastTokens(actionTone: .warning))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct ToastTokens: Sendable, Hashable {
    /// The space inside the toast, around its words. Nil: the theme's padding for large controls
    /// (``Theme/Sizes/controlPadding(_:)`` at the large control size).
    public var padding: Theme.ControlPadding?
    /// The space between the toast and the edge of the screen it shows at. Nil: the theme's large space.
    public var margin: CGFloat?
    /// The tone of the toast's action. Nil: the accent.
    public var actionTone: Tone?
    /// The widest a toast grows, in points, so on a wide screen it stays a note rather than a bar. Nil:
    /// ``standardMaximumWidth``.
    public var maximumWidth: CGFloat?

    /// The widest a toast grows unless the tokens give another: 560 points.
    public static let standardMaximumWidth: CGFloat = 560

    /// Creates toast tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space inside the toast, around its words.
    ///   - margin: The space between the toast and the edge of the screen it shows at.
    ///   - actionTone: The tone of the toast's action.
    ///   - maximumWidth: The widest a toast grows, in points.
    public init(
        padding: Theme.ControlPadding? = nil,
        margin: CGFloat? = nil,
        actionTone: Tone? = nil,
        maximumWidth: CGFloat? = nil
    ) {
        self.padding = padding
        self.margin = margin
        self.actionTone = actionTone
        self.maximumWidth = maximumWidth
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ToastTokens) -> ToastTokens {
        ToastTokens(
            padding: overrides.padding ?? padding,
            margin: overrides.margin ?? margin,
            actionTone: overrides.actionTone ?? actionTone,
            maximumWidth: overrides.maximumWidth ?? maximumWidth
        )
    }
}
