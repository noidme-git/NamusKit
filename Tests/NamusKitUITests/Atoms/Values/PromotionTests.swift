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
        #expect(status.resolved == .ineligible(reason: reason, progress: shown))
    }

    @Test("Other statuses show as they are")
    func unchanged() {
        let reason = Text("Not for this card")
        for status in [Promotion.Status.applicable, .applied, .ineligible(reason: reason), .used, .expired] {
            #expect(status.resolved == status)
        }
    }

    /// A coupon a person already used, or one whose time ran out, isn't one they could still earn: it was ineligible,
    /// with no reason the app could give.
    @Test("Used and expired are statuses of their own, apart from each other and from not eligible yet")
    func usedAndExpired() {
        let reason = Text("Add ₹200 more to use this coupon")
        #expect(Promotion.Status.used != .expired)
        for ended in [Promotion.Status.used, .expired] {
            #expect(ended != .ineligible(reason: reason))
            #expect(ended != .applicable && ended != .applied)
        }
    }

    @Test("An offer has no end date and no group unless the app gives them")
    func noEndOrGroup() {
        let offer = Promotion(id: "offer", title: Text("10% off"))
        #expect(offer.validUntil == nil)
        #expect(offer.group == nil)
    }

    @Test("An offer keeps the moment it's valid until and the title of the group the app puts it in")
    func endAndGroupKept() {
        let offer = Promotion(
            id: "bank-10",
            title: Text(verbatim: "10% off with select bank cards"),
            validUntil: Self.end,
            group: Text(verbatim: "Bank offers"),
            status: .applied
        )
        #expect(offer.validUntil == Self.end)
        #expect(offer.group == Text(verbatim: "Bank offers"))
        #expect(offer.status == .applied)
    }

    /// A list draws an offer again only when its value changes: an end or a group that didn't count would leave the
    /// old one showing.
    @Test("Two offers that differ only in their end, or only in their group, are different offers")
    func endAndGroupCount() {
        let plain = Promotion(id: "bank-10", title: Text(verbatim: "10% off with select bank cards"))
        var offer = plain
        offer.validUntil = Self.end
        #expect(offer != plain)
        offer = plain
        offer.group = Text(verbatim: "Bank offers")
        #expect(offer != plain)
    }

    /// Thursday, 31 December 2026, 18:29:59 UTC: the last moment of the 31st in India.
    private static let end = Date(timeIntervalSince1970: 1_798_741_799)
}
