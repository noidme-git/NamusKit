import Foundation
import NamusKitCore

/// An offer a buyer makes on a listing, and the rounds of counteroffers that follow, until one side accepts,
/// declines or withdraws, or time runs out.
///
/// The marketplace's rules for offers are a ``ListingOffer/Negotiation``, the one owner of how an offer moves: a
/// step that breaks them is refused there. An offer only changes through it, or as the backend says.
///
/// ```swift
/// if offer.turn(at: now) == offer.side(of: me) { showAnswers() }
/// let lastAmount = offer.latest.amount
/// ```
public struct ListingOffer: Sendable, Hashable, Identifiable, Codable {
    /// The offer's identifier, made on the buyer's device.
    public var id: ID
    /// The listing the offer is on.
    public var listingID: Listing.ID
    /// The person who made the offer.
    public var buyer: PersonID
    /// The listing's owner.
    public var seller: PersonID
    /// The currency of every round, as an ISO 4217 code: the listing's.
    public var currencyCode: String
    /// The amounts each side named, the opening one first; never empty.
    public private(set) var rounds: [Round]
    /// Where the offer is, as last recorded; ``state(at:)`` adds expiry.
    public var state: State
    /// When the side whose turn it is must answer by; nil for no limit.
    public var expirationDate: Date?
    /// When the offer last changed.
    public var modificationDate: Date

    /// Creates an offer.
    ///
    /// - Parameters:
    ///   - id: Its identifier.
    ///   - listingID: The listing it's on.
    ///   - buyer: The person who made it.
    ///   - seller: The listing's owner.
    ///   - currencyCode: The currency of every round.
    ///   - opening: The buyer's first amount.
    ///   - counters: The rounds after it, oldest first.
    ///   - state: Where it is.
    ///   - expirationDate: When the side whose turn it is must answer by; nil for no limit.
    ///   - modificationDate: When it last changed.
    public init(
        id: ID,
        listingID: Listing.ID,
        buyer: PersonID,
        seller: PersonID,
        currencyCode: String,
        opening: Round,
        counters: [Round] = [],
        state: State,
        expirationDate: Date? = nil,
        modificationDate: Date
    ) {
        self.id = id
        self.listingID = listingID
        self.buyer = buyer
        self.seller = seller
        self.currencyCode = currencyCode
        self.rounds = [opening] + counters
        self.state = state
        self.expirationDate = expirationDate
        self.modificationDate = modificationDate
    }

    /// The latest round: the amount on the table now.
    public var latest: Round {
        rounds[rounds.count - 1]
    }

    /// Where the offer is at `date`: expired once an open offer passes its expiration date, otherwise its state.
    public func state(at date: Date) -> State {
        let isWaiting = state == .made || state == .countered
        guard isWaiting, let expirationDate, expirationDate <= date else { return state }
        return .expired
    }

    /// Whether the offer still waits for an answer at `date`.
    public func isOpen(at date: Date) -> Bool {
        switch state(at: date) {
        case .made, .countered: true
        case .accepted, .declined, .withdrawn, .expired: false
        }
    }

    /// The side whose answer the offer waits for at `date`: the one that didn't name the latest amount; nil once
    /// it's closed.
    public func turn(at date: Date) -> Side? {
        guard isOpen(at: date) else { return nil }
        return latest.side == .buyer ? .seller : .buyer
    }

    /// The side `person` is on; nil when they're neither the buyer nor the seller.
    public func side(of person: PersonID) -> Side? {
        if person == buyer { return .buyer }
        if person == seller { return .seller }
        return nil
    }

    /// The offer with `round` added as the latest: the one way its rounds grow.
    func adding(_ round: Round) -> ListingOffer {
        var offer = self
        offer.rounds.append(round)
        return offer
    }
}

extension ListingOffer {
    /// An offer's identifier, made on the buyer's device, so making one twice is one offer: 1 to 128 bytes of
    /// UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier, for an offer made on this device.
        public init() {
            self = .random()
        }

        /// Creates an offer's identifier from its text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// An amount one side named, and when.
    public struct Round: Sendable, Hashable, Codable {
        /// The amount, in the offer's currency.
        public var amount: Decimal
        /// The side that named it.
        public var side: Side
        /// When it was named.
        public var date: Date

        /// Creates a round.
        ///
        /// - Parameters:
        ///   - amount: The amount, in the offer's currency.
        ///   - side: The side that named it.
        ///   - date: When it was named.
        public init(amount: Decimal, side: Side, date: Date) {
            self.amount = amount
            self.side = side
            self.date = date
        }
    }

    /// A side of an offer.
    public enum Side: String, Sendable, Hashable, Codable, CaseIterable {
        /// The person who made the offer.
        case buyer
        /// The listing's owner.
        case seller
    }

    /// Where an offer is.
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        /// Made, and waiting for the seller.
        case made
        /// Answered with another amount, and waiting for the other side.
        case countered
        /// Accepted at the latest amount.
        case accepted
        /// Turned down.
        case declined
        /// Taken back by the side that named the latest amount.
        case withdrawn
        /// Not answered in time.
        case expired
    }

    /// An answer to an offer.
    public enum Response: Sendable, Hashable, Codable {
        /// Another amount, from the side whose turn it is.
        case counter(Decimal)
        /// Yes to the latest amount, from the side whose turn it is.
        case accept
        /// No, from the side whose turn it is.
        case decline
        /// Taking the latest amount back, from the side that named it.
        case withdraw

        /// The kind of answer, without its amount.
        public var kind: Kind {
            switch self {
            case .counter: .counter
            case .accept: .accept
            case .decline: .decline
            case .withdraw: .withdraw
            }
        }
    }

    /// The fields an offer is coded in.
    private enum CodingKeys: String, CodingKey {
        case id
        case listingID
        case buyer
        case seller
        case currencyCode
        case rounds
        case state
        case expirationDate
        case modificationDate
    }

    /// Decodes an offer, checking it has at least one round.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when its rounds are empty, and `DecodingError` for any other value
    ///   that doesn't decode.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rounds = try container.decode([Round].self, forKey: .rounds)
        guard let opening = rounds.first else {
            throw DecodingError.dataCorruptedError(
                forKey: .rounds,
                in: container,
                debugDescription: "An offer has at least one round."
            )
        }
        self.init(
            id: try container.decode(ID.self, forKey: .id),
            listingID: try container.decode(Listing.ID.self, forKey: .listingID),
            buyer: try container.decode(PersonID.self, forKey: .buyer),
            seller: try container.decode(PersonID.self, forKey: .seller),
            currencyCode: try container.decode(String.self, forKey: .currencyCode),
            opening: opening,
            counters: Array(rounds.dropFirst()),
            state: try container.decode(State.self, forKey: .state),
            expirationDate: try container.decodeIfPresent(Date.self, forKey: .expirationDate),
            modificationDate: try container.decode(Date.self, forKey: .modificationDate)
        )
    }
}

extension ListingOffer.Response {
    /// A kind of answer to an offer.
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// Another amount.
        case counter
        /// Yes to the latest amount.
        case accept
        /// No.
        case decline
        /// Taking the latest amount back.
        case withdraw
    }
}
