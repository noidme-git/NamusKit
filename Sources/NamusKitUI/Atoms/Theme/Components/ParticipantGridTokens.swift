import SwiftUI

/// Values that change how a call's grid of people looks: the space between their tiles, the width of your own tile in
/// its corner on a one-to-one call, and the height of the row of small tiles under someone shown large.
/// ``ParticipantGrid`` draws with them; each tile is the app's, such as a ``ParticipantTile``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the grid is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CallScreen()
///     .componentTokens(\.participantGrid, ParticipantGridTokens(spacing: 2, yourWidth: 112))
/// ```
public struct ParticipantGridTokens: Sendable, Hashable {
    /// The space between tiles. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// The width of your own tile in its corner, which is a third taller than wide. Nil: 96 points.
    public var yourWidth: CGFloat?
    /// The height of the row of small tiles under someone shown large. Nil: 120 points.
    public var stripHeight: CGFloat?

    /// Creates participant grid tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between tiles.
    ///   - yourWidth: The width of your own tile in its corner.
    ///   - stripHeight: The height of the row of small tiles under someone shown large.
    public init(spacing: CGFloat? = nil, yourWidth: CGFloat? = nil, stripHeight: CGFloat? = nil) {
        self.spacing = spacing
        self.yourWidth = yourWidth
        self.stripHeight = stripHeight
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ParticipantGridTokens) -> ParticipantGridTokens {
        ParticipantGridTokens(
            spacing: overrides.spacing ?? spacing,
            yourWidth: overrides.yourWidth ?? yourWidth,
            stripHeight: overrides.stripHeight ?? stripHeight
        )
    }

    /// The standard width of your own tile, in points at the regular density.
    static let standardYourWidth: CGFloat = 96

    /// The standard height of the row of small tiles, in points at the regular density.
    static let standardStripHeight: CGFloat = 120
}
