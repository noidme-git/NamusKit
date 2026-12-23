import Foundation
import NamusKitCore
import NamusKitPlaces

extension Listing {
    /// Where a listing is, as coarsely as its owner chose: a place's name, and the backend's region and an
    /// approximate coordinate for scopes and searches.
    public struct Locality: Sendable, Hashable, Codable {
        /// The place's name, as the backend words it, such as a neighbourhood and a town.
        public var name: String
        /// The backend's region the place is in, for scopes and searches; nil when it names none.
        public var regionCode: String?
        /// About where the place is; nil when the backend gives no coordinate.
        public var coordinate: Coordinate?

        /// Creates a locality.
        ///
        /// - Parameters:
        ///   - name: The place's name, as the backend words it.
        ///   - regionCode: The backend's region; nil when it names none.
        ///   - coordinate: About where the place is; nil when unknown.
        public init(name: String, regionCode: String? = nil, coordinate: Coordinate? = nil) {
            self.name = name
            self.regionCode = regionCode
            self.coordinate = coordinate
        }
    }

    /// How a listing was closed.
    public struct Closing: Sendable, Hashable, Codable {
        /// Whether the deal went through.
        public var outcome: Outcome
        /// Who the thing went to, when the owner says; nil when they don't.
        public var counterparty: PersonID?
        /// When the listing was closed.
        public var closedDate: Date

        /// Creates a closing.
        ///
        /// - Parameters:
        ///   - outcome: Whether the deal went through.
        ///   - counterparty: Who it went to; nil when the owner doesn't say.
        ///   - closedDate: When it was closed.
        public init(outcome: Outcome, counterparty: PersonID? = nil, closedDate: Date) {
            self.outcome = outcome
            self.counterparty = counterparty
            self.closedDate = closedDate
        }
    }

    /// How many people looked at a listing, saved it and asked about it, as the backend counts them.
    public struct Statistics: Sendable, Hashable, Codable {
        /// How many times the listing was viewed.
        public var views: Int
        /// How many people saved it.
        public var saves: Int
        /// How many people asked about it.
        public var inquiries: Int

        /// Creates a listing's counts.
        ///
        /// - Parameters:
        ///   - views: How many times it was viewed.
        ///   - saves: How many people saved it.
        ///   - inquiries: How many people asked about it.
        public init(views: Int = 0, saves: Int = 0, inquiries: Int = 0) {
            self.views = views
            self.saves = saves
            self.inquiries = inquiries
        }
    }
}

extension Listing.Closing {
    /// Whether a closed listing's deal went through.
    public enum Outcome: String, Sendable, Hashable, Codable, CaseIterable {
        /// Sold, let, filled or done.
        case completed
        /// Taken back by its owner without a deal.
        case withdrawn
    }
}
