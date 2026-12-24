import Foundation
import NamusKitCore
import NamusKitListings
import Testing

/// What time does to a snapshot, and when it next does something, worked out from the snapshot alone.
struct SnapshotTimeTests {
    /// An offer on the sample bicycle, open unless `state` says otherwise, lapsing at `expirationDate`.
    static func offer(_ id: String, state: ListingOffer.State = .made, expirationDate: Date?) -> ListingOffer {
        ListingOffer(
            id: .sample(id),
            listingID: Samples.bicycle().id,
            buyer: Samples.buyer,
            seller: Samples.seller,
            currencyCode: "EUR",
            opening: ListingOffer.Round(amount: 400, side: .buyer, date: Samples.hour(-1)),
            state: state,
            expirationDate: expirationDate,
            modificationDate: Samples.hour(-1)
        )
    }

    /// An allowance of five listings, ending and renewing at the dates given.
    static func allowance(endDate: Date? = nil, renewalDate: Date? = nil) -> Allowance {
        Allowance(
            id: .sample("allowance-1"),
            purpose: .listings,
            granted: 5,
            source: .free,
            endDate: endDate,
            renewalDate: renewalDate
        )
    }

    @Test("The next change is the earliest date still to come that time acts on")
    func nextChange() {
        var snapshot = ListingsSnapshot(
            ownListings: [Samples.bicycle(expirationDate: Samples.day(5), placements: [
                Samples.placement(endDate: Samples.day(4))
            ])],
            viewedListings: [Samples.bicycle(state: .closed, expirationDate: Samples.hour(1))],
            offers: [
                Self.offer("offer-1", expirationDate: Samples.day(3)),
                Self.offer("offer-2", state: .accepted, expirationDate: Samples.hour(2))
            ],
            allowances: [Self.allowance(endDate: Samples.day(6), renewalDate: Samples.day(2))]
        )
        #expect(snapshot.nextChange(after: Samples.now, lifecycle: .standard) == Samples.day(2))
        #expect(snapshot.nextChange(after: Samples.day(2), lifecycle: .standard) == Samples.day(3))
        #expect(snapshot.nextChange(after: Samples.day(3), lifecycle: .standard) == Samples.day(4))
        #expect(snapshot.nextChange(after: Samples.day(4), lifecycle: .standard) == Samples.day(5))
        #expect(snapshot.nextChange(after: Samples.day(5), lifecycle: .standard) == Samples.day(6))
        #expect(snapshot.nextChange(after: Samples.day(6), lifecycle: .standard) == nil)

        snapshot.allowances = []
        snapshot.offers = []
        snapshot.ownListings[0].placements = []
        let neverExpiring = ListingLifecycle.standard.removing([ListingLifecycle.Transition(.live, .expire, .expired)])
        #expect(snapshot.nextChange(after: Samples.now, lifecycle: neverExpiring) == nil)
    }

    @Test("Advancing past their dates expires listings and offers, ends placements and drops allowances")
    func advanced() {
        let snapshot = ListingsSnapshot(
            ownListings: [
                Samples.bicycle(
                    expirationDate: Samples.day(1), placements: [Samples.placement(endDate: Samples.day(1))]
                ),
                Samples.bicycle(state: .paused, expirationDate: Samples.day(1))
            ],
            offers: [
                Self.offer("offer-1", expirationDate: Samples.day(1)),
                Self.offer("offer-2", state: .declined, expirationDate: Samples.day(1)),
                Self.offer("offer-3", expirationDate: Samples.day(9))
            ],
            allowances: [Self.allowance(endDate: Samples.day(1)), Self.allowance(renewalDate: Samples.day(1))]
        )
        let later = snapshot.advanced(to: Samples.day(2), lifecycle: .standard)
        #expect(later.ownListings.map(\.state) == [.expired, .expired])
        #expect(later.ownListings[0].placements.map(\.state) == [.ended])
        #expect(later.offers.map(\.state) == [.expired, .declined, .made])
        #expect(later.allowances == [Self.allowance(renewalDate: Samples.day(1))])

        let keepsPaused = ListingLifecycle.standard.removing([ListingLifecycle.Transition(.paused, .expire, .expired)])
        #expect(snapshot.advanced(to: Samples.day(2), lifecycle: keepsPaused).ownListings.map(\.state) == [
            .expired, .paused
        ])
        #expect(snapshot.advanced(to: Samples.now, lifecycle: .standard) == snapshot)
    }
}
