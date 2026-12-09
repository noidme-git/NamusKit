/// Values that change how message bubbles are shaped. ``BubbleShape`` draws with them.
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

    /// Creates bubble tokens; each value left out keeps the theme's.
    ///
    /// - Parameter drawsTail: Whether the first bubble of a run has a tail.
    public init(drawsTail: Bool? = nil) {
        self.drawsTail = drawsTail
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: BubbleTokens) -> BubbleTokens {
        BubbleTokens(drawsTail: overrides.drawsTail ?? drawsTail)
    }
}
