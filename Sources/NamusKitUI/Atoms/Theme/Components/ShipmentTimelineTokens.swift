import SwiftUI

/// Values that change how a shipment's tracking lays out: the space between its parts, and the side of each item's
/// photo. ``ShipmentTimeline`` draws with them; its stages take their look from ``StatusTimelineTokens``, and its
/// problem from the banner's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the tracking is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// OrderPage()
///     .componentTokens(\.shipmentTimeline, ShipmentTimelineTokens(itemSide: 56))
/// ```
public struct ShipmentTimelineTokens: Sendable, Hashable {
    /// The space between the arrival, the items, the problem, the stages and the help button, and between the items.
    /// Nil: the theme's medium space.
    public var spacing: CGFloat?
    /// The side of each item's photo. Nil: the side of the theme's regular controls.
    public var itemSide: CGFloat?

    /// Creates shipment tracking tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the tracking's parts, and between the items.
    ///   - itemSide: The side of each item's photo.
    public init(spacing: CGFloat? = nil, itemSide: CGFloat? = nil) {
        self.spacing = spacing
        self.itemSide = itemSide
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ShipmentTimelineTokens) -> ShipmentTimelineTokens {
        ShipmentTimelineTokens(
            spacing: overrides.spacing ?? spacing,
            itemSide: overrides.itemSide ?? itemSide
        )
    }
}
