import SwiftUI

/// Values that change how message bubbles are shaped and spaced. ``BubbleShape`` and ``Bubble`` draw with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// var components = Theme.Components()
/// components.bubble = BubbleTokens(drawsTail: false)
/// let theme = Theme(brand: brand, components: components)
/// ```
///
/// A bubble's colours and edge are its surface role's (``SurfaceRole/outgoingBubble`` and
/// ``SurfaceRole/incomingBubble``), which the theme's surfaces decide and its checks cover
/// (``Theme/verify(overrides:)``).
public struct BubbleTokens: Sendable, Hashable {
    /// Whether the first bubble of a run points at its author's side with a tail. Without tails, bubbles are rounded
    /// rectangles that keep no room for one. Nil: tails, as every built-in family draws them.
    public var drawsTail: Bool?
    /// The padding between a bubble's edge and what it holds, in points at the regular density. Nil: the theme's
    /// small space.
    public var padding: CGFloat?
    /// The space between a bubble's parts, such as its quote, its words and its time, in points at the regular
    /// density. Nil: the theme's extra-extra-small space.
    public var spacing: CGFloat?

    /// Creates bubble tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - drawsTail: Whether the first bubble of a run has a tail.
    ///   - padding: The padding between a bubble's edge and what it holds.
    ///   - spacing: The space between a bubble's parts.
    public init(drawsTail: Bool? = nil, padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.drawsTail = drawsTail
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: BubbleTokens) -> BubbleTokens {
        BubbleTokens(
            drawsTail: overrides.drawsTail ?? drawsTail,
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing
        )
    }
}
