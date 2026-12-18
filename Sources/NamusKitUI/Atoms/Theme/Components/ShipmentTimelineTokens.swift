import SwiftUI

/// Values that change how a shipment's tracking lays out: the space around its parts on its card, the space between
/// them, and the side of each item's photo. ``ShipmentTimeline`` draws with them; its card takes its look from the
/// theme's card surface, its stages from ``StatusTimelineTokens``, and its problem from the banner's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the tracking is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// OrderPage()
///     .componentTokens(\.shipmentTimeline, ShipmentTimelineTokens(itemSide: 56))
/// ```
public struct ShipmentTimelineTokens: Sendable, Hashable {
    /// The space between the card's edge and the parts on it. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the arrival, the items, the problem, the stages and the help button, and between the items.
    /// Nil: the theme's medium space.
    public var spacing: CGFloat?
    /// The side of each item's photo. Nil: the side of the theme's regular controls.
    public var itemSide: CGFloat?

    /// Creates shipment tracking tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space between the card's edge and the parts on it.
    ///   - spacing: The space between the tracking's parts, and between the items.
    ///   - itemSide: The side of each item's photo.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil, itemSide: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
        self.itemSide = itemSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ShipmentTimelineTokens) -> ShipmentTimelineTokens {
        ShipmentTimelineTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            itemSide: overrides.itemSide ?? itemSide
        )
    }
}
