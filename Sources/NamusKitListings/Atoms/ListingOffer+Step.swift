import Foundation

extension ListingOffer {
    /// One step of an offer: making it, or answering it.
    ///
    /// It's what a person does, before the marketplace's rules take it: ``ListingOffer/Negotiation`` applies it to
    /// the offer, or refuses it.
    public enum Step: Sendable, Hashable, Codable {
        /// Making a new offer on a listing, of an amount in a currency.
        case make(ListingOffer.ID, listing: Listing.ID, amount: Decimal, currencyCode: String)
        /// Answering an offer.
        case respond(ListingOffer.ID, Response)

        /// The offer the step makes or answers.
        public var offerID: ListingOffer.ID {
            switch self {
            case .make(let id, _, _, _), .respond(let id, _): id
            }
        }
    }

    /// A page of offers, and where the next one starts.
    public struct Results: Sendable, Hashable {
        /// The offers on this page.
        public var offers: [ListingOffer]
        /// The backend's mark for the next page; nil on the last.
        public var nextPage: String?

        /// Creates a page of offers.
        ///
        /// - Parameters:
        ///   - offers: The offers on it.
        ///   - nextPage: The backend's mark for the next page; nil on the last.
        public init(offers: [ListingOffer], nextPage: String? = nil) {
            self.offers = offers
            self.nextPage = nextPage
        }
    }
}
