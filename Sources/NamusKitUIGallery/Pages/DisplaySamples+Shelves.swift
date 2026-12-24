import NamusKitUI
import SwiftUI

/// What the samples of a product card, a shelf of cards and a rail split show: the app's items in a card's menu, a
/// shop's aisles and the products picked for a person; and those samples' drawings, which the gallery reads with the
/// group's view.
extension DisplaySampleView {
    /// The app's two items in a product card's menu, after the card's own.
    static let productMenuItems = [
        MenuAction(id: "similar", String("More like this"), systemImage: "square.grid.2x2") {},
        MenuAction(id: "hide", String("Not interested"), systemImage: "eye.slash") {}
    ]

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

/// What an aisle holds, as an app's pane beside a rail: the aisle's heading over its products, the theme's small space
/// apart.
struct AisleSample: View {
    let name: String

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(Text(verbatim: name))
            ForEach(["Apples", "Bananas", "Mangoes", "Oranges"], id: \.self) { product in
                Text(verbatim: product)
            }
        }
    }
}

/// The samples of a product card's accessory and cart, a shelf of cards, a rail split and an offer's rows, apart from
/// the view's body so it stays short.
extension DisplaySampleView {
    /// One of the samples of a product card with the app's accessory or with its quantity in the cart; nothing for the
    /// other samples, which the group's view draws.
    @ViewBuilder
    func productCardSample(_ sample: DisplaySample) -> some View {
        switch sample {
        case .productCardAccessory:
            ProductCardAccessorySample()
        case .productCardInCart:
            ProductCardCartSample()
        default:
            EmptyView()
        }
    }

    /// One of the samples of a shelf of cards; nothing for the other samples, which the group's view draws.
    @ViewBuilder
    func shelfSample(_ sample: DisplaySample) -> some View {
        switch sample {
        case .shelf:
            // Products picked for the person: two whole cards and a quarter of the next, with See All.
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
        default:
            EmptyView()
        }
    }

    /// One of the samples of a rail of choices beside its pane, or of one provider's offer; nothing for the other
    /// samples, which the group's view draws.
    @ViewBuilder
    func railOrOfferSample(_ sample: DisplaySample) -> some View {
        switch sample {
        case .railSplit:
            // A shop's aisles in the rail, Fruit chosen, and what Fruit holds beside them.
            RailSplit(items: Self.aisles, selection: .constant("Fruit")) { aisle in
                Label(aisle.id, systemImage: aisle.symbol)
            } pane: { aisle in
                AisleSample(name: aisle.id)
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
                addTitle: Text(verbatim: "Add to Cart"),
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
                addTitle: Text(verbatim: "Add to Cart"),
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
}

/// A product's card with the app's compare toggle under its words and two items of the app's in its menu, the toggle
/// changing as an app's state would.
struct ProductCardAccessorySample: View {
    @State private var isCompared = false

    var body: some View {
        ProductCard(
            DisplaySampleView.product,
            isSaved: .constant(false),
            onAdd: {},
            onExplainSponsored: {},
            menuItems: DisplaySampleView.productMenuItems,
            onOpen: {},
            accessory: {
                Toggle(isOn: $isCompared) {
                    Text(verbatim: "Compare")
                }
                .toggleStyle(.selectionMark)
            }
        )
    }
}

/// A product's card with two in the cart, whose stepper changes the quantity, and whose plus puts one back once it's
/// taken out, as an app's state would.
struct ProductCardCartSample: View {
    @State private var quantity = 2

    var body: some View {
        ProductCard(
            DisplaySampleView.product,
            isSaved: .constant(false),
            cartQuantity: $quantity,
            onAdd: { quantity = 1 },
            onExplainSponsored: {},
            onOpen: {}
        )
    }
}
