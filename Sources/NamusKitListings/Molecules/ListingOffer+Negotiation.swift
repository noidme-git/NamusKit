import Foundation
import NamusKitCore

extension ListingOffer {
    /// The marketplace's rules for offers: how long each answer may take, how many rounds an offer may have, how many
    /// open offers a buyer may have on a listing, and whether offers need a price open to them.
    ///
    /// The kit owns an offer's state: ``applying(_:by:listing:offer:openOffers:at:)`` works out what a step makes of
    /// an offer, whichever way the step came, and a backend or a conversation only carries it.
    ///
    /// - A make needs a live listing owned by someone else, with a price, open to offers when the rules say so;
    ///   otherwise it's ``ListingsError/notAllowed``. Its amount must be above zero and in the price's currency
    ///   (``ListingsError/invalidAmount``), and a buyer with as many open offers on the listing as allowed gets
    ///   ``ListingsError/limitReached``. It opens the offer with the buyer's round.
    /// - The side whose turn it is may counter, accept or decline. A counter must be above zero and differ from the
    ///   latest amount (``ListingsError/invalidAmount``), and one past the most rounds is
    ///   ``ListingsError/limitReached``.
    /// - The side whose round is the latest may withdraw.
    /// - An answer dated more than ``clockTolerance`` before the offer's last change is ``ListingsError/notAllowed``,
    ///   and none is offered then: a late signature can't take a past turn, and two phones whose clocks differ by
    ///   less take the same answers.
    /// - A step on an offer past its expiration date is ``ListingsError/expired``, and any other step is
    ///   ``ListingsError/notAllowed``. A make for an offer already there is ``ListingsError/duplicate``, and an
    ///   answer to an offer that isn't there is ``ListingsError/notFound``.
    ///
    /// Accepting doesn't close the listing: its owner closes it, and may name the buyer in its
    /// ``Listing/Closing/counterparty``.
    ///
    /// ```swift
    /// let rules = ListingOffer.Negotiation(answerWindow: .seconds(48 * 3_600), maximumRounds: 6)
    /// let offer = try rules.applying(step, by: person, listing: listing, offer: nil, openOffers: open, at: now)
    /// ```
    public struct Negotiation: Sendable, Hashable {
        /// How long each side has to answer the latest round, after which the offer expires; nil for no limit.
        public var answerWindow: Duration?
        /// The most rounds an offer may have, its opening one included; nil for no limit.
        public var maximumRounds: Int?
        /// The most open offers one buyer may have on one listing; nil for no limit.
        public var openOffersPerBuyer: Int?
        /// Whether offers may be made only where the owner said the price is open to them.
        public var requiresNegotiablePrice: Bool
        /// How far apart two phones' clocks may be: an answer dated up to this long before the offer's last change is
        /// taken, as the other side's clock may run ahead; one dated earlier is ``ListingsError/notAllowed``. Zero
        /// takes only an answer dated at or after the last change.
        public var clockTolerance: Duration

        /// Creates the rules for offers.
        ///
        /// - Parameters:
        ///   - answerWindow: How long each side has to answer; nil, the default, for no limit.
        ///   - maximumRounds: The most rounds an offer may have, its opening one included; nil, the default, for no
        ///     limit.
        ///   - openOffersPerBuyer: The most open offers one buyer may have on one listing; one by default, nil for no
        ///     limit.
        ///   - requiresNegotiablePrice: Whether offers need a price open to them; true by default.
        ///   - clockTolerance: How long before the offer's last change an answer may be dated; 5 minutes by default.
        public init(
            answerWindow: Duration? = nil,
            maximumRounds: Int? = nil,
            openOffersPerBuyer: Int? = 1,
            requiresNegotiablePrice: Bool = true,
            clockTolerance: Duration = .seconds(5 * 60)
        ) {
            self.answerWindow = answerWindow
            self.maximumRounds = maximumRounds
            self.openOffersPerBuyer = openOffersPerBuyer
            self.requiresNegotiablePrice = requiresNegotiablePrice
            self.clockTolerance = clockTolerance
        }

        /// A common marketplace's rules: no time limit and no limit on rounds, one open offer a buyer on a listing,
        /// offers only on a price open to them, and clocks taken to differ by up to 5 minutes.
        public static let standard = Negotiation()

        /// Whether `buyer` may make an offer on `listing` at `date`, whatever its amount: the listing is live,
        /// someone else's and priced, open to offers when the rules say so, and the buyer has fewer open offers on it
        /// than allowed.
        ///
        /// - Parameter openOffers: Offers the app knows of; those by `buyer` on `listing` open at `date` count.
        public func canMakeOffer(
            on listing: Listing,
            by buyer: PersonID,
            openOffers: [ListingOffer],
            at date: Date
        ) -> Bool {
            mayMakeOffer(on: listing, by: buyer, at: date)
                && isAtLimit(on: listing, by: buyer, openOffers: openOffers, at: date) == false
        }

        /// The answers `person` may give to `offer` at `date`, in the order ``ListingOffer/Response/Kind`` lists
        /// them: counter, while a round is left, accept and decline on their turn; withdraw on their own round; none
        /// for someone not in it, once it's closed, or more than ``clockTolerance`` before its last change.
        public func responses(to offer: ListingOffer, by person: PersonID, at date: Date) -> [Response.Kind] {
            guard let side = offer.side(of: person), let turn = offer.turn(at: date),
                  isAnswerable(offer, at: date) else { return [] }
            guard side == turn else { return [.withdraw] }
            return hasRoundLeft(after: offer) ? [.counter, .accept, .decline] : [.accept, .decline]
        }

        /// The offer `step` by `person` makes, at `date`, under these rules.
        ///
        /// Pure and deterministic: the same step on the same offer at the same moment gives the same offer, so a
        /// backend and the app's checks share it.
        ///
        /// - Parameters:
        ///   - step: The make or the answer.
        ///   - person: Who takes the step.
        ///   - listing: The listing the offer is on.
        ///   - offer: The offer the step answers as it stands; nil for a make.
        ///   - openOffers: Offers the app knows of; those by the buyer on the listing open at `date` count toward
        ///     ``openOffersPerBuyer``.
        ///   - date: When the step is taken.
        /// - Returns: The offer as the step leaves it.
        /// - Throws: The rule the step breaks, as the rules above say.
        public func applying( // swiftlint:disable:this function_parameter_count - a step, and all it's checked against
            _ step: Step,
            by person: PersonID,
            listing: Listing,
            offer: ListingOffer?,
            openOffers: [ListingOffer],
            at date: Date
        ) throws(ListingsError) -> ListingOffer {
            switch step {
            case .make(let id, let listingID, let amount, let currencyCode):
                guard offer == nil else { throw .duplicate }
                guard listingID == listing.id else { throw .notAllowed }
                guard mayMakeOffer(on: listing, by: person, at: date) else { throw .notAllowed }
                guard amount > 0, currencyCode == listing.content.pricing?.currencyCode else { throw .invalidAmount }
                guard isAtLimit(on: listing, by: person, openOffers: openOffers, at: date) == false else {
                    throw .limitReached
                }
                return ListingOffer(
                    id: id,
                    listingID: listing.id,
                    buyer: person,
                    seller: listing.owner,
                    currencyCode: currencyCode,
                    opening: Round(amount: amount, side: .buyer, date: date),
                    state: .made,
                    expirationDate: expirationDate(after: date),
                    modificationDate: date
                )
            case .respond(let id, let response):
                guard let offer, offer.id == id else { throw .notFound }
                return try answering(offer, with: response, by: person, listing: listing, at: date)
            }
        }

        /// The offer `response` by `person` makes of `offer`, at `date`.
        private func answering(
            _ offer: ListingOffer,
            with response: Response,
            by person: PersonID,
            listing: Listing,
            at date: Date
        ) throws(ListingsError) -> ListingOffer {
            guard offer.listingID == listing.id, let side = offer.side(of: person), isAnswerable(offer, at: date) else {
                throw .notAllowed
            }
            if offer.state(at: date) == .expired {
                throw .expired
            }
            // The side whose turn it is counters, accepts or declines; the side of the latest round only withdraws.
            guard let turn = offer.turn(at: date), (side == turn) == (response != .withdraw) else {
                throw .notAllowed
            }
            var answered = offer
            switch response {
            case .counter(let amount):
                answered = try countering(offer, with: amount, by: side, at: date)
            case .accept:
                answered.state = .accepted
            case .decline:
                answered.state = .declined
            case .withdraw:
                answered.state = .withdrawn
            }
            answered.modificationDate = date
            return answered
        }

        /// `offer` with `side`'s counter of `amount` at `date` as its latest round, expiring at the end of the answer
        /// window.
        private func countering(
            _ offer: ListingOffer,
            with amount: Decimal,
            by side: Side,
            at date: Date
        ) throws(ListingsError) -> ListingOffer {
            guard amount > 0, amount != offer.latest.amount else { throw .invalidAmount }
            guard hasRoundLeft(after: offer) else { throw .limitReached }
            var countered = offer.adding(Round(amount: amount, side: side, date: date))
            countered.state = .countered
            countered.expirationDate = expirationDate(after: date)
            return countered
        }

        /// Whether `buyer` may make an offer on `listing` at `date`, whatever its amount and their open offers: it's
        /// live, someone else's and priced, and open to offers when the rules say so.
        private func mayMakeOffer(on listing: Listing, by buyer: PersonID, at date: Date) -> Bool {
            guard listing.isLive(at: date), listing.owner != buyer, let pricing = listing.content.pricing else {
                return false
            }
            return pricing.isNegotiable || requiresNegotiablePrice == false
        }

        /// Whether `buyer` has as many open offers on `listing` at `date` as the rules allow.
        private func isAtLimit(
            on listing: Listing,
            by buyer: PersonID,
            openOffers: [ListingOffer],
            at date: Date
        ) -> Bool {
            guard let openOffersPerBuyer else { return false }
            let open = openOffers.lazy.filter { offer in
                offer.listingID == listing.id && offer.buyer == buyer && offer.isOpen(at: date)
            }
            return open.count >= openOffersPerBuyer
        }

        /// Whether an answer dated `date` may answer `offer`: it's no earlier than ``earliestAnswerDate(for:)``.
        private func isAnswerable(_ offer: ListingOffer, at date: Date) -> Bool {
            date >= earliestAnswerDate(for: offer)
        }

        /// The first moment an answer to `offer` may be dated: ``clockTolerance`` before its last change, as the clock
        /// of the side that made the change may run ahead.
        func earliestAnswerDate(for offer: ListingOffer) -> Date {
            offer.modificationDate.addingTimeInterval(-clockTolerance.timeInterval)
        }

        /// Whether `offer` may have another round.
        private func hasRoundLeft(after offer: ListingOffer) -> Bool {
            maximumRounds.map { offer.rounds.count < $0 } ?? true
        }

        /// When an offer answered at `date` expires: at the end of the answer window, or never without one.
        private func expirationDate(after date: Date) -> Date? {
            answerWindow.map { date.addingTimeInterval($0.timeInterval) }
        }
    }
}
