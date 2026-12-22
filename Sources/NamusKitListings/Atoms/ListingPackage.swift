import Foundation
import NamusKitCore

/// Something the marketplace sells that grants allowances: more listings, or placements for a while, in some
/// categories and regions.
///
/// The app sells it through its own store or another way, then redeems the payment with the backend, which grants
/// the allowances.
public struct ListingPackage: Sendable, Hashable, Identifiable, Codable {
    /// The package's identifier, as the backend names it.
    public var id: ID
    /// The package's name, in the backend's words.
    public var title: String
    /// What it grants.
    public var grants: [Grant]
    /// Where what it grants can be used.
    public var scope: Allowance.Scope
    /// How long what it grants lasts once bought; nil for no limit.
    public var validity: Duration?
    /// What it costs.
    public var price: Decimal
    /// The currency of its price, as an ISO 4217 code.
    public var currencyCode: String
    /// The product a store sells it as; nil when it's paid for another way.
    public var storeProductID: String?
    /// Whether it's for one listing, as a placement is, rather than an allowance for many.
    public var appliesToOneListing: Bool

    /// Creates a package.
    ///
    /// - Parameters:
    ///   - id: Its identifier.
    ///   - title: Its name, in the backend's words.
    ///   - grants: What it grants.
    ///   - scope: Where what it grants can be used; everywhere by default.
    ///   - validity: How long what it grants lasts; nil for no limit.
    ///   - price: What it costs.
    ///   - currencyCode: The currency of its price.
    ///   - storeProductID: The product a store sells it as; nil when paid another way.
    ///   - appliesToOneListing: Whether it's for one listing.
    public init(
        id: ID,
        title: String,
        grants: [Grant],
        scope: Allowance.Scope = .everywhere,
        validity: Duration? = nil,
        price: Decimal,
        currencyCode: String,
        storeProductID: String? = nil,
        appliesToOneListing: Bool = false
    ) {
        self.id = id
        self.title = title
        self.grants = grants
        self.scope = scope
        self.validity = validity
        self.price = price
        self.currencyCode = currencyCode
        self.storeProductID = storeProductID
        self.appliesToOneListing = appliesToOneListing
    }

    /// A package's identifier, as the backend names it: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the package.
        public let rawValue: String

        /// Creates a package's identifier from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// Something a package grants.
    public enum Grant: Sendable, Hashable, Codable {
        /// A number of listings.
        case listings(count: Int)
        /// A number of placements of a kind, each lasting `duration`.
        case placement(Listing.Placement.Kind, duration: Duration, count: Int)
        /// A number of something else the marketplace meters, in its own words.
        case other(String, count: Int)
    }
}
