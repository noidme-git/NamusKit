import SwiftUI

/// Values that change how toasts look: the space inside them and around them, and the tone of their action.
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

    /// Creates toast tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space inside the toast, around its words.
    ///   - margin: The space between the toast and the edge of the screen it shows at.
    ///   - actionTone: The tone of the toast's action.
    public init(padding: Theme.ControlPadding? = nil, margin: CGFloat? = nil, actionTone: Tone? = nil) {
        self.padding = padding
        self.margin = margin
        self.actionTone = actionTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ToastTokens) -> ToastTokens {
        ToastTokens(
            padding: overrides.padding ?? padding,
            margin: overrides.margin ?? margin,
            actionTone: overrides.actionTone ?? actionTone
        )
    }
}
