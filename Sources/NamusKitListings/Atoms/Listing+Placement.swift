import Foundation
import NamusKitCore

extension Listing {
    /// A placement that shows a listing above others for a while, such as at the top of its category or highlighted
    /// in the results.
    ///
    /// Money may have bought it or not: ``isPaid`` has no default, so whoever makes one says which, and a paid one
    /// makes the listing an ad (``Listing/isSponsored(at:)``).
    public struct Placement: Sendable, Hashable, Codable, Identifiable {
        /// The placement's identifier, as the backend names it.
        public var id: ID
        /// What the placement does, in the marketplace's own words for it.
        public var kind: Kind
        /// Whether money bought the placement, which makes the listing an ad while it's active.
        public var isPaid: Bool
        /// Where the placement is in its life.
        public var state: State
        /// When the placement starts.
        public var startDate: Date
        /// When the placement ends; nil when it runs until it's ended.
        public var endDate: Date?

        /// Creates a placement.
        ///
        /// - Parameters:
        ///   - id: The placement's identifier.
        ///   - kind: What it does, in the marketplace's words.
        ///   - isPaid: Whether money bought it.
        ///   - state: Where it is in its life.
        ///   - startDate: When it starts.
        ///   - endDate: When it ends; nil when it runs until it's ended.
        public init(id: ID, kind: Kind, isPaid: Bool, state: State, startDate: Date, endDate: Date? = nil) {
            self.id = id
            self.kind = kind
            self.isPaid = isPaid
            self.state = state
            self.startDate = startDate
            self.endDate = endDate
        }

        /// Whether the placement lifts its listing at `date`: it's active, it has started, and it hasn't ended.
        public func isActive(at date: Date) -> Bool {
            state == .active && startDate <= date && endDate.map { date < $0 } ?? true
        }
    }
}

extension Listing.Placement {
    /// A placement's identifier, as the backend names it: 1 to 128 bytes of UTF-8, compared as it is and never
    /// shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the placement.
        public let rawValue: String

        /// Creates a placement's identifier from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What a placement does, in the marketplace's own words, such as "top" or "highlight": 1 to 128 bytes of
    /// UTF-8, compared as it is. The app words it for people.
    public struct Kind: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The marketplace's word for the kind.
        public let rawValue: String

        /// Creates a kind from the marketplace's word for it; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// Where a placement is in its life.
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        /// Bought or granted, and not started.
        case pending
        /// Lifting the listing during its dates.
        case active
        /// Over: its time ran out or it was used up.
        case ended
        /// Cancelled before it ran its course, as after a refund.
        case voided
    }
}
