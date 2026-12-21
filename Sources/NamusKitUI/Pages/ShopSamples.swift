import SwiftUI

/// The samples of the components about buying and orders: the offers on an order, its delivery slot, its installment
/// plans, a question about a product, a shop's categories, a person's saved collections, and two of a cart's rows, a
/// line of an order's summary and a line with extras at its limit. Those two belong with the display samples' cart
/// rows, but that file is at swiftlint's 400-line limit, and the website gallery reads a sample's helper views from its
/// own group's file only, so they sit here.
enum ShopSample: String, CaseIterable {
    case promotionList
    case slotPicker
    case questionAnswerRow
    case installmentPlanPicker
    case categoryTile
    case collectionCard
    case cartRowSummary
    case cartRowExtras
}

/// One of the shop samples, drawn with the theme above it.
struct ShopSampleView: View {
    let sample: ShopSample

    private static let width: CGFloat = 360

    var body: some View {
        switch sample {
        case .promotionList:
            // Apply and Remove are the app's work: the sample's do nothing.
            PromotionList(
                String("Offers"),
                promotions: Self.offers,
                endedTitle: Text(verbatim: "Used and expired"),
                onApply: { _ in },
                onRemove: { _ in }
            )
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
        case .cartRowSummary:
            // A line of an order about to be placed: read-only, with how many, and what stops it being ordered.
            CartRow(summary: Self.summaryLine, quantity: 2)
                .frame(width: Self.width)
        case .cartRowExtras:
            CartRowExtrasSample()
                .frame(width: Self.width)
        }
    }

    /// A shirt among an order's lines that can't be delivered to the order's address.
    static let summaryLine = CartLine(
        id: "summary-line",
        title: Text(verbatim: "Cotton shirt"),
        details: Text(verbatim: "Indigo, M"),
        price: Price(amount: 499, currencyCode: "INR"),
        issue: Text(verbatim: "Doesn't deliver to this address")
    )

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

    /// A bank card offer in use, under the bank offers; a coupon with a code, terms and a last day, and a coupon the
    /// order isn't big enough for yet, which shows once a person shows all, under the coupons; and a coupon used
    /// already and an offer that expired, in their closed section at the end.
    static let offers = [
        Promotion(
            id: "bank",
            title: Text(verbatim: "10% off with select bank cards"),
            detail: Text(verbatim: "Up to ₹1,500 on orders over ₹5,000"),
            group: Text(verbatim: "Bank offers"),
            status: .applied
        ),
        Promotion(
            id: "first",
            title: Text(verbatim: "₹100 off your first order"),
            code: "FIRST100",
            terms: Text(verbatim: "Valid once for each account."),
            validUntil: endOfYear,
            group: Text(verbatim: "Coupons")
        ),
        Promotion(
            id: "save",
            title: Text(verbatim: "₹200 off orders over ₹999"),
            code: "SAVE200",
            group: Text(verbatim: "Coupons"),
            status: .ineligible(reason: Text(verbatim: "Add ₹200 more to use this coupon"), progress: 0.8)
        ),
        Promotion(
            id: "welcome",
            title: Text(verbatim: "₹50 off your next order"),
            code: "WELCOME50",
            group: Text(verbatim: "Coupons"),
            status: .used
        ),
        Promotion(
            id: "festive",
            title: Text(verbatim: "15% off festive picks"),
            validUntil: Date(timeIntervalSince1970: 1_794_700_000),
            status: .expired
        )
    ]

    /// The last moment of 2026 in India.
    private static let endOfYear = Date(timeIntervalSince1970: 1_798_741_799)
}

/// A line in the cart at the most one order may hold, with the app's words about that limit, installation attached,
/// which the app removes, and the app's own actions after Remove.
private struct CartRowExtrasSample: View {
    @State private var quantity = 2

    var body: some View {
        CartRow(
            Self.line,
            quantity: $quantity,
            onSaveForLater: {},
            actions: [MenuAction(id: "share", Text(verbatim: "Share"), perform: {})],
            onRemoveAddOn: { _ in },
            onRemove: {}
        )
    }

    /// A kettle two may be ordered of at a time, with installation attached and a longer warranty not taken.
    private static let line = CartLine(
        id: "extras-line",
        title: Text(verbatim: "Electric kettle"),
        details: Text(verbatim: "1.5 litres, steel"),
        price: Price(amount: 1_299, currencyCode: "INR"),
        maximumQuantity: 2,
        limitNote: Text(verbatim: "Up to 2 per order"),
        addOns: [
            CartLine.AddOn(
                id: "install",
                title: Text(verbatim: "Installation"),
                price: Price(amount: 199, currencyCode: "INR"),
                isAttached: true
            ),
            CartLine.AddOn(
                id: "warranty",
                title: Text(verbatim: "Extended warranty"),
                price: Price(amount: 349, currencyCode: "INR")
            )
        ]
    )
}
