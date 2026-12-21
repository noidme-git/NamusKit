import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// The moment the deal card's drive draws at: fixed, so each draws the same phase each time.
    private static let dealMoment = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// Draws a ``DealCard`` whose product, words and identifier are the app's text, live with few left, then opens it
    /// through the seam its button calls, and returns what it writes.
    static func driveDealCard(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        let product = ProductSummary(
            id: appText,
            title: words,
            price: Price(amount: 899, currencyCode: "INR"),
            stock: .limited(remaining: 2),
            isSponsored: false
        )
        _ = Stage(
            DealCardFace(
                product: product,
                now: dealMoment,
                opening: nil,
                ends: dealMoment.addingTimeInterval(3 * 3_600),
                claim: DealCard.Claim(0.5, label: words)
            ) {}
            .frame(width: 180)
            .log(log)
        )
        DealCardLook.open(product.id, events: DealCardEvents(log: log)) {}
        return [Written(.debug, "appeared phase=almostGone"), Written(.info, "opened item=<redacted>")]
    }
}
