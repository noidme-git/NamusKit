import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// An offer on a listing as a request row's status and its action bar's actions, for the buyer and the seller in each
/// state.
struct RequestMappingTests {
    let listing = Samples.bicycle(pricing: Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: true))

    /// The buyer's offer of 400 euros made yesterday, countered by the seller at 430 when `countered`, in `state`, and
    /// expiring in two days.
    func offer(_ state: ListingOffer.State = .made, countered: Bool = false) -> ListingOffer {
        ListingOffer(
            id: .sample("offer-1"), listingID: listing.id, buyer: Samples.buyer, seller: Samples.seller,
            currencyCode: "EUR",
            opening: .init(amount: 400, side: .buyer, date: Samples.day(-1)),
            counters: countered ? [.init(amount: 430, side: .seller, date: Samples.day(-1))] : [],
            state: state, expirationDate: Samples.day(2), modificationDate: Samples.day(-1)
        )
    }

    @Test(
        "Where an offer stands for each side",
        arguments: [
            (ListingOffer.State.made, false, Samples.buyer, RequestStatus.sent),
            (.made, false, Samples.seller, .received),
            (.countered, true, Samples.buyer, .received),
            (.countered, true, Samples.seller, .sent),
            (.accepted, false, Samples.buyer, .accepted),
            (.declined, false, Samples.seller, .declined),
            (.withdrawn, false, Samples.buyer, .notSent),
            (.made, false, Samples.stranger, .notSent)
        ]
    )
    func status(_ state: ListingOffer.State, _ countered: Bool, _ viewer: PersonID, _ status: RequestStatus) {
        #expect(RequestStatus(offer(state, countered: countered), viewer: viewer, at: Samples.now) == status)
    }

    @Test("No offer hasn't been sent, and an open one past its expiry has expired")
    func noneAndExpired() {
        #expect(RequestStatus(nil, viewer: Samples.buyer, at: Samples.now) == .notSent)
        #expect(RequestStatus(offer(), viewer: Samples.buyer, at: Samples.day(3)) == .expired)
        #expect(RequestStatus(offer(), viewer: Samples.seller, at: Samples.day(3)) == .expired)
    }

    /// The actions `viewer` has on `offer` now.
    func actions(_ offer: ListingOffer?, _ viewer: PersonID, open: [ListingOffer] = []) -> Set<RequestAction> {
        RequestAction.available(
            for: offer, viewer: viewer, listing: listing, negotiation: .standard, openOffers: open, at: Samples.now
        )
    }

    @Test("The side whose turn it is may accept or decline; the other may withdraw its round")
    func openActions() {
        #expect(actions(offer(), Samples.seller) == [.accept, .decline])
        #expect(actions(offer(), Samples.buyer) == [.cancel])
        #expect(actions(offer(.countered, countered: true), Samples.buyer) == [.accept, .decline])
        #expect(actions(offer(.countered, countered: true), Samples.seller) == [.cancel])
    }

    @Test("A buyer may send an offer where the rules let them, once theirs was withdrawn or expired")
    func sending() {
        #expect(actions(nil, Samples.buyer) == [.send])
        #expect(actions(offer(.withdrawn), Samples.buyer) == [.send])
        #expect(actions(nil, Samples.seller) == [])
        #expect(actions(nil, Samples.buyer, open: [offer()]) == [])
        let fixed = Samples.bicycle()
        let onFixed = RequestAction.available(
            for: nil, viewer: Samples.buyer, listing: fixed, negotiation: .standard, openOffers: [], at: Samples.now
        )
        #expect(onFixed == [])
    }

    @Test("An accepted or declined offer has no actions")
    func closed() {
        #expect(actions(offer(.accepted), Samples.seller) == [])
        #expect(actions(offer(.accepted), Samples.buyer) == [])
        #expect(actions(offer(.declined), Samples.buyer) == [])
    }
}
