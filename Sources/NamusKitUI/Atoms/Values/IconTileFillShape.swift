import SwiftUI

// An icon tile's shape is a value beneath the components that draw tiles: the component tokens that choose a tile's
// shape (a feature row's, a place row's) sit below every component, so the shape is declared here, with the values,
// and `IconTile` itself with the molecules. A nested type's namespace doesn't decide its level (docs/KITS.md).

extension IconTile {
    /// The shape a tile's glyph sits on.
    public enum FillShape: Sendable, Hashable, CaseIterable {
        /// A circle: an action, or a permission's or a result's symbol.
        case circle
        /// A square with the theme's small corners: a settings row's symbol, an item in a sheet of choices.
        case roundedSquare
    }
}
