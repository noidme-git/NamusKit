import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// An allowance as a quota meter's quota.
struct QuotaMappingTests {
    @Test("An allowance of any number is unlimited")
    func unlimited() {
        let allowance = Allowance(id: .sample("free"), purpose: .listings, granted: nil, used: 4, source: .free)
        #expect(Quota(allowance) == .unlimited)
    }

    @Test("A limited allowance leaves what's left of what it grants, renewing and ending on its dates")
    func limited() {
        let allowance = Allowance(
            id: .sample("monthly"), purpose: .listings, granted: 10, used: 3, source: .free,
            endDate: Samples.day(60), renewalDate: Samples.day(20)
        )
        #expect(Quota(allowance) == .limited(
            remaining: 7, total: 10, renewalDate: Samples.day(20), endDate: Samples.day(60)
        ))
        let usedUp = Allowance(id: .sample("pack"), purpose: .listings, granted: 2, used: 5, source: .free)
        #expect(Quota(usedUp) == .limited(remaining: 0, total: 2))
    }
}
