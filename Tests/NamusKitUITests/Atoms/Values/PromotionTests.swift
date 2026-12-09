import SwiftUI
import Testing
@testable import NamusKitUI

struct PromotionTests {
    @Test("An offer applies unless the app says otherwise")
    func applicableByDefault() {
        #expect(Promotion(id: "offer", title: Text("10% off")).status == .applicable)
    }

    @Test("An ineligible offer's progress shows inside 0 to 1, and none when it isn't a number", arguments: [
        (0.8, 0.8),
        (-0.5, 0),
        (2, 1),
        (Double.nan, nil)
    ] as [(Double, Double?)])
    func progress(given: Double, shown: Double?) {
        let reason = Text("Add ₹200 more to use this coupon")
        let status = Promotion.Status.ineligible(reason: reason, progress: given)
        let offer = Promotion(id: "offer", title: Text("₹200 off"), status: status)
        #expect(offer.shownStatus == .ineligible(reason: reason, progress: shown))
    }

    @Test("Other statuses show as they are")
    func unchanged() {
        let reason = Text("Not for this card")
        for status in [Promotion.Status.applicable, .applied, .ineligible(reason: reason)] {
            #expect(Promotion(id: "offer", title: Text("Offer"), status: status).shownStatus == status)
        }
    }
}
