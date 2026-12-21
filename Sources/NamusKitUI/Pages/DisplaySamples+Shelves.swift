import SwiftUI

/// What the samples of a shelf of cards, a rail split and an offer's rows show, and how they're drawn.
extension DisplaySampleView {
    /// One of the samples of a shelf of cards, a rail of choices beside its pane, or one provider's offer; nothing for
    /// the other samples, which the group's view draws.
    @ViewBuilder
    func shelfOrRow(_ sample: DisplaySample) -> some View {
        switch sample {
        case .shelf:
            // Products picked for the person: two whole cards and a quarter of the next, with See all.
            Shelf(String("Picks for you"), items: Self.picks) { product in
                ProductCard(product) {}
                    .productCardStyle(.compact)
            } onSeeAll: {}
            .frame(width: Self.sectionWidth)
        case .shelfLoading:
            // The same shelf while the products load: placeholder cards.
            Shelf(String("Picks for you"), items: [ProductSummary](), phase: .loading) { product in
                ProductCard(product) {}
            }
            .frame(width: Self.sectionWidth)
        case .shelfFailed:
            // The same shelf once the products failed to load: the app's line, with Try Again.
            Shelf(
                String("Picks for you"),
                items: [ProductSummary](),
                phase: .failed,
                failure: Text(verbatim: "Your picks didn't load.")
            ) { product in
                ProductCard(product) {}
            } onRetry: {}
            .frame(width: Self.sectionWidth)
        case .railSplit:
            // A shop's aisles in the rail, Fruit chosen, and what Fruit holds beside them.
            RailSplit(items: Self.aisles, selection: .constant("Fruit")) { aisle in
                Label(aisle.id, systemImage: aisle.symbol)
            } pane: { aisle in
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(Text(verbatim: aisle.id))
                    ForEach(["Apples", "Bananas", "Mangoes", "Oranges"], id: \.self) { name in
                        Text(verbatim: name)
                    }
                }
            }
            .frame(width: Self.sectionWidth, height: 320)
        case .listingRow:
            // The featured offer of a phone, with its free delivery, its provider and how they're rated.
            ListingRow(
                price: Price(amount: 79_900, currencyCode: "INR"),
                delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery")),
                provider: Text(verbatim: "Sold by Corner Shop"),
                rating: RatingSummary(average: 4.3, count: 1_204),
                highlight: Highlight(Text(verbatim: "Featured offer")),
                addTitle: Text(verbatim: "Add to cart"),
                index: 0,
                onAdd: {},
                onOpenProvider: {}
            )
            .frame(width: Self.sectionWidth)
        case .listingRowOutOfStock:
            // Another provider's offer, out of stock: its price unavailable, and no add button.
            ListingRow(
                price: Price(amount: 78_000, currencyCode: "INR"),
                provider: Text(verbatim: "Sold by Hill Road Traders"),
                addTitle: Text(verbatim: "Add to cart"),
                index: 1,
                isAvailable: false,
                onAdd: {},
                onOpenProvider: {}
            )
            .frame(width: Self.sectionWidth)
        default:
            EmptyView()
        }
    }

    /// A shop's aisles, each with its symbol.
    static let aisles = [
        SampleAisle(id: "Fruit", symbol: "carrot"),
        SampleAisle(id: "Vegetables", symbol: "leaf"),
        SampleAisle(id: "Dairy", symbol: "drop"),
        SampleAisle(id: "Bakery", symbol: "birthday.cake")
    ]

    /// Five products picked for a person: the gallery's shirt in five colours, none of them sponsored.
    static let picks: [ProductSummary] = ["Indigo", "Red", "Green", "Black", "White"].enumerated()
        .map { index, colour in
            var product = DisplaySampleView.product
            product.id = "pick-\(index)"
            product.subtitle = Text(verbatim: colour)
            product.isSponsored = false
            return product
        }
}

/// An aisle of a shop, as the rail split's sample shows one.
struct SampleAisle: Identifiable {
    let id: String
    let symbol: String
}
