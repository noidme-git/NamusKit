import SwiftUI

/// The samples of the components about buying and orders: the offers on an order, its delivery slot, its installment
/// plans, a question about a product, a shop's categories, a person's saved collections, shelves of products, a
/// stored balance put towards an order, a shop's aisles beside what each holds, and one product's offers from
/// several providers.
enum ShopSample: String, CaseIterable {
    case promotionList
    case slotPicker
    case questionAnswerRow
    case installmentPlanPicker
    case categoryTile
    case collectionCard
    case shelf
    case shelfLoading
    case shelfFailed
    case storedBalanceRow
    case storedBalanceRowUnavailable
    case railSplit
    case listingRow
    case listingRowOutOfStock
}

/// One of the shop samples, drawn with the theme above it.
struct ShopSampleView: View {
    let sample: ShopSample

    private static let width: CGFloat = 360

    var body: some View {
        switch sample {
        case .promotionList:
            PromotionList(String("Offers"), promotions: Self.offers)
                .frame(width: Self.width)
        case .slotPicker:
            SlotPicker(String("Delivery slot"), slots: Self.windows, selection: .constant("sat-noon"))
                .environment(\.timeZone, Self.india)
                .frame(width: Self.width)
        case .questionAnswerRow:
            QuestionAnswerRow(
                Self.question,
                isHelpful: .constant(true),
                onSeeAllAnswers: {},
                onAnswer: {},
                onReport: {}
            )
            .frame(width: Self.width)
        case .installmentPlanPicker:
            InstallmentPlanPicker(String("Pay in installments"), plans: Self.plans, selection: .constant("3"))
                .frame(width: Self.width)
        case .categoryTile:
            // The first tile the category shown; the second's picture a placeholder, as while it loads.
            HStack(alignment: .top) {
                CategoryTile(String("Shoes"), image: nil, isSelected: true) {}
                CategoryTile(String("Home and kitchen"), image: nil) {}
                CategoryTile(String("Books"), image: nil) {}
            }
            .frame(width: Self.width)
        case .collectionCard:
            // A shared list with Share, and a private one with no covers yet, which shows the placeholder.
            HStack(alignment: .top) {
                CollectionCard(String("Birthday ideas"), count: 12, covers: [], isShared: true) {} onShare: {}
                CollectionCard(String("Kitchen"), count: 1, covers: []) {}
            }
            .frame(width: Self.width)
        case .shelf:
            // Products picked for the person: two whole cards and a quarter of the next, with See all.
            Shelf(String("Picks for you"), items: Self.picks) { product in
                ProductCard(product) {}
                    .productCardStyle(.compact)
            } onSeeAll: {}
            .frame(width: Self.width)
        case .shelfLoading:
            // The same shelf while the products load: placeholder cards.
            Shelf(String("Picks for you"), items: [ProductSummary](), phase: .loading) { product in
                ProductCard(product) {}
            }
            .frame(width: Self.width)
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
            .frame(width: Self.width)
        case .storedBalanceRow:
            // A gift card's balance put towards the order: what it pays, and what's left to pay another way.
            StoredBalanceRow(
                Text(verbatim: "Gift card balance"),
                available: Text(verbatim: "₹500 available"),
                applied: Text(verbatim: "₹200 applied"),
                remainder: Text(verbatim: "Pay ₹300 another way"),
                isOn: .constant(true)
            )
            .frame(width: Self.width)
        case .storedBalanceRowUnavailable:
            // Store credit this order can't use, with the app's reason under it.
            StoredBalanceRow(
                Text(verbatim: "Store credit"),
                available: Text(verbatim: "₹80 available"),
                isOn: .constant(false),
                unavailableReason: Text(verbatim: "Can't be used with pay on delivery")
            )
            .frame(width: Self.width)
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
            .frame(width: Self.width, height: 320)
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
            .frame(width: Self.width)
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
            .frame(width: Self.width)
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

    /// Three monthly plans, the shortest chosen with its interest waived, and the longest not open to this purchase.
    static let plans: [InstallmentPlan] = {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        return [
            InstallmentPlan(
                id: "3",
                paymentCount: 3,
                payment: rupees(2_500),
                interest: rupees(0),
                total: rupees(7_500),
                isInterestWaived: true
            ),
            InstallmentPlan(
                id: "6",
                paymentCount: 6,
                payment: rupees(1_300),
                interest: rupees(300),
                annualInterestRate: Decimal(string: "0.15"),
                total: rupees(7_800)
            ),
            InstallmentPlan(
                id: "12",
                paymentCount: 12,
                payment: rupees(680),
                interest: rupees(660),
                total: rupees(8_160),
                isEligible: false
            )
        ]
    }()

    /// A question a buyer answered, with more answers behind it, that has helped twelve people and the person reading.
    static let question = QuestionSummary(
        id: "fit",
        question: Text(verbatim: "Does it fit a 15-inch laptop?"),
        topAnswer: Text(verbatim: "Yes. Mine fits with room for its charger, and the zip closes easily."),
        answerCount: 4,
        helpfulCount: 12,
        date: Date(timeIntervalSince1970: 1_765_000_000),
        answeredBy: .purchase
    )

    /// The time zone the delivery windows are counted in.
    private static let india = TimeZone(identifier: "Asia/Kolkata") ?? .gmt

    /// Two delivery windows on Friday 18 December 2026, the morning's full, and three on the Saturday: one free, one
    /// with few left, chosen, and one with a fee.
    static let windows: [TimeSlot] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = india
        let window = { (id: String, day: Int, hour: Int, availability: TimeSlot.Availability, fee: Decimal?) in
            let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? .distantPast
            return TimeSlot(
                id: id,
                interval: DateInterval(start: start, duration: 2 * 60 * 60),
                availability: availability,
                fee: fee.map { Price(amount: $0, currencyCode: "INR") }
            )
        }
        return [
            window("fri-am", 18, 9, .full, 30),
            window("fri-pm", 18, 14, .available, 30),
            window("sat-am", 19, 9, .available, 0),
            window("sat-noon", 19, 11, .limited(Text(verbatim: "2 left")), 30),
            window("sat-pm", 19, 18, .available, 50)
        ]
    }()

    /// A bank card offer in use, a coupon with a code and terms, and a coupon the order isn't big enough for yet, which
    /// shows once a person shows all.
    static let offers = [
        Promotion(
            id: "bank",
            title: Text(verbatim: "10% off with select bank cards"),
            detail: Text(verbatim: "Up to ₹1,500 on orders over ₹5,000"),
            status: .applied
        ),
        Promotion(
            id: "first",
            title: Text(verbatim: "₹100 off your first order"),
            code: "FIRST100",
            terms: Text(verbatim: "Valid once for each account, until 31 December.")
        ),
        Promotion(
            id: "save",
            title: Text(verbatim: "₹200 off orders over ₹999"),
            code: "SAVE200",
            status: .ineligible(reason: Text(verbatim: "Add ₹200 more to use this coupon"), progress: 0.8)
        )
    ]
}

/// An aisle of a shop, as the rail split's sample shows one.
struct SampleAisle: Identifiable {
    let id: String
    let symbol: String
}
