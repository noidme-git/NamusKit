import SwiftUI

/// A product card's words, from the leading edge, as its style shows them: the sponsored mark, the highlights, the
/// name and the subtitle, the rating and the colours; then the price, the stock where it isn't plainly in stock, "In
/// cart" while the product is there, the delivery promise in its compact form and the notes, with room after them for
/// the plus button where it sits in the card's corner.
///
/// - Used by: ``ProductCard``.
struct ProductCardWords: View {
    /// What the card shows.
    let product: ProductSummary
    /// The card's lengths where it's drawn.
    let metrics: ProductCardMetrics
    /// Whether "In cart" shows after the price.
    let showsInCart: Bool
    /// Whether the words keep room after the price for the plus button over them.
    let reservesAdd: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.productCardStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if product.isSponsored {
                SponsoredMark()
            }
            if style.showsDetails {
                // Placed by their order: a product's highlights are drawn as one list, never moved, added to or
                // animated one by one, and a `Text` gives them no key of their own.
                ForEach(Array(product.highlights.enumerated()), id: \.offset) { _, highlight in
                    HighlightLabel(highlight: highlight)
                }
            }
            product.title
                .textRole(.body)
                .lineLimit(theme.stacksContent ? nil : style.titleLineLimit)
                .fixedSize(horizontal: false, vertical: true)
            if style.showsDetails {
                if let subtitle = product.subtitle {
                    subtitle
                        .textRole(.secondary)
                        .lineLimit(theme.labelLineLimit)
                }
                if let rating = product.rating {
                    RatingIndicator(rating, style: .compact)
                }
                ProductCardSwatches(fills: product.swatches.uniqued(), maximum: metrics.maximumSwatches)
            }
            HStack(alignment: .bottom, spacing: metrics.spacing) {
                VStack(alignment: .leading, spacing: metrics.spacing) {
                    purchase
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if reservesAdd {
                    // The plus button sits over this room, beside the card's button, as wide as it's drawn here.
                    Color.clear
                        .frame(width: metrics.addRoom, height: metrics.addRoom)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textMarkRoom()
    }

    /// The price, one price with the price it sold at before, a range or a price per period, the stock where it isn't
    /// plainly in stock, "In cart" while the product is there, then the app's delivery promise, in its compact form,
    /// and the app's notes, as many as the style keeps room for.
    @ViewBuilder
    private var purchase: some View {
        if let price = product.price {
            PriceLabel(price, original: product.originalPrice)
        }
        if product.stock.resolved != .inStock {
            StockStatusText(product.stock)
        }
        if showsInCart {
            Label {
                Text(ProductCardLook.inCart)
            } icon: {
                Icon(systemImage: ProductCardLook.inCartSymbol, coloring: .inherited)
            }
            .labelStyle(CaptionLabelStyle(tone: .success))
        }
        if style.showsDetails, let delivery = product.delivery {
            DeliveryPromiseLine(delivery, style: .compact)
        }
        // Placed by their order, as the highlights are: the app gives its notes as one list.
        ForEach(Array(product.notes.prefix(style.maximumNotes).enumerated()), id: \.offset) { _, note in
            HighlightLabel(highlight: note)
        }
    }
}
