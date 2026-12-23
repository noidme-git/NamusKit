import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitUI

extension RequestStatus {
    /// Where `offer` stands for `viewer` at `date`, as a request row shows it.
    ///
    /// - ``RequestStatus/notSent``: no offer, one withdrawn, or one the viewer has no part in.
    /// - ``RequestStatus/received``: open, on the viewer's turn.
    /// - ``RequestStatus/sent``: open, on the other side's turn.
    /// - ``RequestStatus/accepted`` and ``RequestStatus/declined``: as it was answered.
    /// - ``RequestStatus/expired``: open past its expiry by `date`.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - offer: The offer; nil for none.
    ///   - viewer: The person the row is shown to: the buyer or the seller.
    ///   - date: The moment it's shown at, which decides whether it has expired.
    public init(_ offer: ListingOffer?, viewer: PersonID, at date: Date) {
        guard let offer, let side = offer.side(of: viewer) else {
            self = .notSent
            return
        }
        self = switch offer.state(at: date) {
        case .made, .countered: offer.turn(at: date) == side ? .received : .sent
        case .accepted: .accepted
        case .declined: .declined
        case .withdrawn: .notSent
        case .expired: .expired
        }
    }
}

extension RequestAction {
    /// What `viewer` may do with `offer` at `date`, under the marketplace's `negotiation`, as a request's action bar
    /// offers it: send an offer where they may make one
    /// (``NamusKitListings/ListingOffer/Negotiation/canMakeOffer(on:by:openOffers:at:)``) and theirs wasn't sent, was
    /// withdrawn or expired; accept and decline on their turn; and withdraw, as cancel, on their own round. An accepted
    /// or declined offer has no actions: a new offer after it is a new request, with no offer of its own yet.
    ///
    /// A counter-offer needs an amount, so it's the app's to offer, beside the bar, where the negotiation's
    /// ``NamusKitListings/ListingOffer/Negotiation/responses(to:by:at:)`` allow it.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameters:
    ///   - offer: The viewer's offer on the listing, or the one they were made; nil for none.
    ///   - viewer: The person the bar is shown to.
    ///   - listing: The listing the offer is on.
    ///   - negotiation: The marketplace's rules for offers.
    ///   - openOffers: The offers the app knows of, which count toward the open offers a buyer may have.
    ///   - date: The moment it's shown at.
    public static func available( // swiftlint:disable:this function_parameter_count - all it's checked against
        for offer: ListingOffer?,
        viewer: PersonID,
        listing: Listing,
        negotiation: ListingOffer.Negotiation,
        openOffers: [ListingOffer],
        at date: Date
    ) -> Set<RequestAction> {
        guard let offer, offer.isOpen(at: date) else {
            let status = RequestStatus(offer, viewer: viewer, at: date)
            let canSend = (status == .notSent || status == .expired)
                && negotiation.canMakeOffer(on: listing, by: viewer, openOffers: openOffers, at: date)
            return canSend ? [.send] : []
        }
        return Set(negotiation.responses(to: offer, by: viewer, at: date).compactMap { response -> RequestAction? in
            switch response {
            case .accept: .accept
            case .decline: .decline
            case .withdraw: .cancel
            case .counter: nil
            }
        })
    }
}
