import SwiftUI

/// What the samples of a list of offers and of a question's row show.
extension DisplaySampleView {
    /// The width of the samples that take a screen's width: a list of offers, a question's row, a row of tiles or
    /// cards.
    static let sectionWidth: CGFloat = 360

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
