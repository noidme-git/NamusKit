import NamusKitUI
import SwiftUI

/// What the sample of a row in a list of orders shows: a delivered order of four lines, two of them shown, with the
/// app's actions.
extension DisplaySampleView {
    /// The shirt, two of it, a mug, a lamp and a rug, delivered on 4 Dec 2026.
    static let order = OrderSummary(
        id: "sample-order",
        status: Text(verbatim: "Delivered"),
        statusTone: .success,
        date: Date(timeIntervalSince1970: 1_796_371_200),
        lines: [
            OrderSummary.Line(cartLine, quantity: 2),
            OrderSummary.Line(
                CartLine(
                    id: "mug",
                    title: Text(verbatim: "Steel mug"),
                    image: ImageReference(id: "sample-photo"),
                    price: Price(amount: 249, currencyCode: "INR")
                )
            ),
            OrderSummary.Line(
                CartLine(id: "lamp", title: Text(verbatim: "Desk lamp"), price: Price(amount: 899, currencyCode: "INR"))
            ),
            OrderSummary.Line(
                CartLine(id: "rug", title: Text(verbatim: "Jute rug"), price: Price(amount: 1_499, currencyCode: "INR"))
            )
        ]
    )

    /// The app's actions on the sample order, in its order.
    static let orderActions = [
        MenuAction(id: "return", Text(verbatim: "Return")) {},
        MenuAction(id: "again", Text(verbatim: "Buy again"), systemImage: "arrow.clockwise") {}
    ]
}
