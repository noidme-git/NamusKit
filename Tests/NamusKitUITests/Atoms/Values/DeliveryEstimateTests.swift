import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct DeliveryEstimateTests {
    /// A fixed moment, so no test reads the clock.
    private static let fivePM = Date(timeIntervalSince1970: 1_797_000_000)

    @Test("An estimate has no title and no cut-off unless the app gives them")
    func noTitleOrCutoff() {
        let estimate = DeliveryEstimate(isDeliverable: true)
        #expect(estimate.title == nil)
        #expect(estimate.cutoff == nil)
    }

    @Test("An estimate keeps the app's title and cut-off as given, beside its other facts")
    func titleAndCutoffKept() {
        let arrival = Self.fivePM.addingTimeInterval(86_400)...Self.fivePM.addingTimeInterval(2 * 86_400)
        let estimate = DeliveryEstimate(
            isDeliverable: true,
            title: Text(verbatim: "Express delivery"),
            arrival: arrival,
            cutoff: Self.fivePM,
            fee: Price(amount: 0, currencyCode: "INR"),
            acceptsPaymentOnDelivery: true,
            notes: [Text(verbatim: "Packed with care")]
        )
        #expect(estimate.title == Text(verbatim: "Express delivery"))
        #expect(estimate.cutoff == Self.fivePM)
        #expect(estimate.arrival == arrival)
        #expect(estimate.notes == [Text(verbatim: "Packed with care")])
    }

    /// A view is drawn again only when its value changes: a title or a cut-off that didn't count would leave an old
    /// one showing.
    @Test("Two estimates that differ only in their title, or only in their cut-off, are different estimates")
    func titleAndCutoffCount() {
        let plain = DeliveryEstimate(isDeliverable: true)
        var estimate = plain
        estimate.title = Text(verbatim: "Free delivery")
        #expect(estimate != plain)
        estimate = plain
        estimate.cutoff = Self.fivePM
        #expect(estimate != plain)
        #expect(estimate == DeliveryEstimate(isDeliverable: true, cutoff: Self.fivePM))
    }
}
