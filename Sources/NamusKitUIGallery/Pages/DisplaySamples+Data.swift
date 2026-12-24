import NamusKitUI
import SwiftUI

/// What the samples of a list of offers and of a question's row show.
extension DisplaySampleView {
    /// The width of the samples that take a screen's width: a list of offers, a question's row, a row of tiles or
    /// cards.
    static let sectionWidth: CGFloat = 360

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

    /// A question a buyer answered, with more answers behind it, that has helped twelve other people and the person
    /// reading.
    static let question = QuestionSummary(
        id: "fit",
        question: Text(verbatim: "Does it fit a 15-inch laptop?"),
        topAnswer: Text(verbatim: "Yes. Mine fits with room for its charger, and the zip closes easily."),
        answerCount: 4,
        otherHelpfulCount: 12,
        date: Date(timeIntervalSince1970: 1_765_000_000),
        answeredBy: .purchase
    )
}

/// What the samples of a cart's rows show beyond the shirt in the cart: a line of an order's summary, a line with
/// extras at its limit, and a line that says everything a line can.
extension DisplaySampleView {
    /// The shirt among an order's lines, which can't be delivered to the order's address.
    static let summaryLine = CartLine(
        id: "summary-line",
        title: Text(verbatim: "Cotton shirt"),
        details: Text(verbatim: "Indigo, M"),
        image: ImageReference(id: "sample-photo"),
        price: price,
        issue: Text(verbatim: "Doesn't deliver to this address")
    )

    /// A kettle two may be ordered of at a time, with the app's words about that limit, installation attached and a
    /// longer warranty not taken.
    static let extrasLine = CartLine(
        id: "extras-line",
        title: Text(verbatim: "Electric kettle"),
        details: Text(verbatim: "1.5 litres, steel"),
        image: ImageReference(id: "sample-photo"),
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

    /// The shirt in stock, with a mark, who sells it, the words before its original price and its offers, delivered
    /// free on `day`.
    static func detailedLine(arrivingOn day: Date) -> CartLine {
        var line = cartLine
        line.previousPrice = nil
        line.stock = .inStock
        line.highlights = [Highlight(Text(verbatim: "Quality checked"), systemImage: "checkmark.seal", tone: .success)]
        line.provider = Text(verbatim: "Sold by Seller A")
        line.delivery = DeliveryEstimate(
            isDeliverable: true,
            title: Text(verbatim: "Free delivery"),
            arrival: day...day
        )
        line.originalCaption = Text(verbatim: "MRP")
        line.offersNote = Text(verbatim: "2 offers applied · 1 available")
        return line
    }
}
