import SwiftUI

/// What the samples of a product card, a shelf of cards and a rail split show: the app's items in a card's menu, a
/// shop's aisles and the products picked for a person.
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
