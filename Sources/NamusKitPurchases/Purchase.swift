import Foundation

/// One purchase of a product: a transaction the marketplace signed, from a first payment to each renewal.
///
/// Every renewal of a subscription is a purchase of its own, with its own ``id``; ``originalID`` ties them together.
/// The kit hands an app only purchases whose signature it verified, so a purchase's fields can be trusted.
public struct Purchase: Sendable, Hashable, Identifiable {
    /// Who owns a purchase.
    public enum Ownership: Sendable, Hashable, CaseIterable {
        /// The person bought it.
        case purchased
        /// Someone in the person's family bought it and shares it.
        case familyShared
    }

    /// Which marketplace environment signed a purchase.
    public enum Environment: Sendable, Hashable, CaseIterable {
        /// The live marketplace: real money.
        case production
        /// The marketplace's test environment, for development and beta builds.
        case sandbox
        /// A local test configuration, such as a StoreKit configuration file run from Xcode.
        case localTesting
    }

    /// An offer a purchase was made with.
    public struct Offer: Sendable, Hashable {
        /// How the offer reached the person.
        public enum Kind: Sendable, Hashable, CaseIterable {
            /// The offer a new subscriber gets.
            case introductory
            /// An offer the app presented, signed for the person.
            case promotional
            /// An offer code the person redeemed.
            case code
            /// An offer to win back someone whose subscription lapsed.
            case winBack
        }

        /// How the offer reached the person.
        public var kind: Kind
        /// The offer's identifier, such as an offer code's reference name; nil for an introductory offer.
        public var id: String?

        /// Creates an offer.
        ///
        /// - Parameters:
        ///   - kind: How the offer reached the person.
        ///   - id: The offer's identifier, if it has one.
        public init(kind: Kind, id: String? = nil) {
            self.kind = kind
            self.id = id
        }
    }

    /// The purchase's own identifier. Each renewal of a subscription has a new one.
    public var id: UInt64
    /// The identifier of the first purchase in the chain: the same for a subscription and all its renewals.
    public var originalID: UInt64
    /// The product bought.
    public var productID: String
    /// What kind of product was bought.
    public var productKind: ProductKind
    /// When the marketplace charged for it, or, for a renewal, when the subscription renewed.
    public var purchaseDate: Date
    /// When a subscription period ends; nil for products that don't expire.
    public var expirationDate: Date?
    /// When the marketplace refunded or revoked it; nil while it stands.
    public var revocationDate: Date?
    /// Whether the person moved to a higher subscription in the same group, which replaces this one.
    public var isUpgraded: Bool
    /// Who owns it.
    public var ownership: Ownership
    /// How many were bought at once.
    public var quantity: Int
    /// The offer it was made with; nil for a purchase at the full price.
    public var offer: Offer?
    /// The app's own account identifier the purchase was made with, if the app gave one.
    public var appAccountToken: UUID?
    /// Which marketplace environment signed it.
    public var environment: Environment
    /// The subscription group of a subscription; nil for other products.
    public var subscriptionGroupID: String?

    /// Creates a purchase, as a marketplace reports it.
    ///
    /// - Parameters:
    ///   - id: The purchase's own identifier.
    ///   - originalID: The identifier of the first purchase in the chain; `id` when nil.
    ///   - productID: The product bought.
    ///   - productKind: What kind of product was bought.
    ///   - purchaseDate: When the marketplace charged for it.
    ///   - expirationDate: When a subscription period ends.
    ///   - revocationDate: When it was refunded or revoked.
    ///   - isUpgraded: Whether a higher subscription in the same group replaced it.
    ///   - ownership: Who owns it.
    ///   - quantity: How many were bought at once.
    ///   - offer: The offer it was made with.
    ///   - appAccountToken: The app's own account identifier, if the app gave one.
    ///   - environment: Which marketplace environment signed it.
    ///   - subscriptionGroupID: The subscription group of a subscription.
    public init(
        id: UInt64,
        originalID: UInt64? = nil,
        productID: String,
        productKind: ProductKind,
        purchaseDate: Date,
        expirationDate: Date? = nil,
        revocationDate: Date? = nil,
        isUpgraded: Bool = false,
        ownership: Ownership = .purchased,
        quantity: Int = 1,
        offer: Offer? = nil,
        appAccountToken: UUID? = nil,
        environment: Environment = .production,
        subscriptionGroupID: String? = nil
    ) {
        self.id = id
        self.originalID = originalID ?? id
        self.productID = productID
        self.productKind = productKind
        self.purchaseDate = purchaseDate
        self.expirationDate = expirationDate
        self.revocationDate = revocationDate
        self.isUpgraded = isUpgraded
        self.ownership = ownership
        self.quantity = quantity
        self.offer = offer
        self.appAccountToken = appAccountToken
        self.environment = environment
        self.subscriptionGroupID = subscriptionGroupID
    }

    /// Whether the purchase still grants its product at `date`: not revoked, not replaced by an upgrade, not expired,
    /// and not a consumable, which the app delivers once instead.
    func grantsAccess(at date: Date) -> Bool {
        guard productKind != .consumable, revocationDate == nil, !isUpgraded else { return false }
        guard let expirationDate else { return true }
        return expirationDate > date
    }
}
