import SwiftUI

/// How a ``ProductCard`` lays out: a tile in a grid, a row in a list, or a small tile in a row that scrolls sideways.
public enum ProductCardStyle: Sendable, Hashable, CaseIterable {
    /// The photo across the top, then the product's words, its rating, its colours, its price, its delivery and a note:
    /// for a grid of products. The default.
    case grid
    /// A square photo at the leading edge, and the words beside it, with up to three notes: for a list of products,
    /// such as search results on a narrow screen.
    case list
    /// The photo across the top, then only the name and the price: for a row of products that scrolls sideways, such
    /// as "Similar items".
    case compact

    /// Whether the card shows a product's subtitle, rating and colours, and its delivery after the price: every style
    /// but the compact one.
    var showsDetails: Bool {
        self != .compact
    }

    /// How many of a product's notes the card shows after its price, in the app's order: three in a list, where a row
    /// has room beside its photo, one in a grid, and none in the compact style, which shows only the name and the
    /// price.
    var maximumNotes: Int {
        switch self {
        case .grid: 1
        case .list: 3
        case .compact: 0
        }
    }

    /// The lines a product's name may take before it's cut short: two in every style.
    var titleLineLimit: Int {
        2
    }
}

extension EnvironmentValues {
    /// How the product cards below lay out: as tiles in a grid, unless `.productCardStyle(_:)` says otherwise.
    @Entry var productCardStyle = ProductCardStyle.grid
}

extension View {
    /// Sets how the product cards in this view lay out: as tiles in a grid, the default, as rows in a list, or as
    /// small tiles in a row that scrolls sideways.
    ///
    /// ```swift
    /// LazyVGrid(columns: columns) {
    ///     ForEach(products) { product in
    ///         ProductCard(product) { open(product) }
    ///     }
    /// }
    /// .productCardStyle(.grid)
    /// ```
    ///
    /// It changes only how a card lays out its parts: what VoiceOver reads, what a card offers and what it writes to
    /// the log stay the same. It writes nothing itself.
    ///
    /// - Made of: an environment value the product cards below read.
    /// - Used by: an app's product grids, lists and rows of products.
    ///
    /// - Parameter style: How the product cards lay out.
    public func productCardStyle(_ style: ProductCardStyle) -> some View {
        environment(\.productCardStyle, style)
    }
}
