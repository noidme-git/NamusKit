import Foundation

/// One purchase of a product: a transaction the marketplace signed, from a first payment to each renewal.
///
/// Every renewal of a subscription is a purchase of its own, with its own ``id``; ``originalID`` ties them together.
/// The kit hands an app only purchases whose signature it verified on the device, so a purchase's fields can be
/// trusted there. A server can't trust what an app tells it: send it ``signedRepresentation`` to verify for itself.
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

    /// How an offer reached the person.
    public enum OfferKind: Sendable, Hashable, CaseIterable {
        /// The offer a new subscriber gets.
        case introductory
        /// An offer the app presented, signed for the person.
        case promotional
        /// An offer code the person redeemed.
        case code
        /// An offer to win back someone whose subscription lapsed.
        case winBack
    }

    /// An offer a purchase was made with.
    public struct Offer: Sendable, Hashable {
        /// How the offer reached the person.
        public var kind: OfferKind
        /// The offer's identifier, such as an offer code's reference name; nil for an introductory offer.
        public var id: String?

        /// Creates an offer.
        ///
        /// - Parameters:
        ///   - kind: How the offer reached the person.
        ///   - id: The offer's identifier, if it has one.
        public init(kind: OfferKind, id: String? = nil) {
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
    /// When the marketplace signed this report of the purchase. It signs each report anew, such as the purchase, its
    /// refund and the refund's reversal, so a later state has a later date: ``PurchaseCenter`` skips a report signed
    /// before one it has handled.
    public var signedDate: Date
    /// When an auto-renewable subscription's period ends; nil for other products, including non-renewing
    /// subscriptions, whose length the app decides.
    public var expirationDate: Date?
    /// When the marketplace refunded or revoked it; nil while it stands, and again after the marketplace reverses a
    /// refund.
    public var revocationDate: Date?
    /// How much of the purchase the marketplace refunded, as a percentage from 0 to 100: 100 for a full refund, or
    /// about 33.3 when one of three bought at once was refunded. Nil while the purchase stands, and for a revocation
    /// that isn't a refund, such as a purchase no longer shared by family, which takes back all of it.
    public var revocationPercentage: Decimal?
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
    /// The purchase as the marketplace signed it, in the marketplace's own format, for the app's server to verify for
    /// itself: from the App Store, a JSON Web Signature whose certificate chain leads to Apple's root. Nil when the
    /// marketplace gives none, as for the purchases ``InMemoryMarketplace`` makes. The kit never logs it.
    public var signedRepresentation: String?

    /// Creates a purchase, as a marketplace reports it.
    ///
    /// - Parameters:
    ///   - id: The purchase's own identifier.
    ///   - originalID: The identifier of the first purchase in the chain; `id` when nil.
    ///   - productID: The product bought.
    ///   - productKind: What kind of product was bought.
    ///   - purchaseDate: When the marketplace charged for it.
    ///   - signedDate: When the marketplace signed this report of it; `purchaseDate` when nil, which makes reports
    ///     of the purchase differ only by their state.
    ///   - expirationDate: When a subscription period ends.
    ///   - revocationDate: When it was refunded or revoked.
    ///   - revocationPercentage: How much of it was refunded, from 0 to 100.
    ///   - isUpgraded: Whether a higher subscription in the same group replaced it.
    ///   - ownership: Who owns it.
    ///   - quantity: How many were bought at once.
    ///   - offer: The offer it was made with.
    ///   - appAccountToken: The app's own account identifier, if the app gave one.
    ///   - environment: Which marketplace environment signed it.
    ///   - subscriptionGroupID: The subscription group of a subscription.
    ///   - signedRepresentation: The purchase as the marketplace signed it, in its own format.
    public init(
        id: UInt64,
        originalID: UInt64? = nil,
        productID: String,
        productKind: ProductKind,
        purchaseDate: Date,
        signedDate: Date? = nil,
        expirationDate: Date? = nil,
        revocationDate: Date? = nil,
        revocationPercentage: Decimal? = nil,
        isUpgraded: Bool = false,
        ownership: Ownership = .purchased,
        quantity: Int = 1,
        offer: Offer? = nil,
        appAccountToken: UUID? = nil,
        environment: Environment = .production,
        subscriptionGroupID: String? = nil,
        signedRepresentation: String? = nil
    ) {
        self.id = id
        self.originalID = originalID ?? id
        self.productID = productID
        self.productKind = productKind
        self.purchaseDate = purchaseDate
        self.signedDate = signedDate ?? purchaseDate
        self.expirationDate = expirationDate
        self.revocationDate = revocationDate
        self.revocationPercentage = revocationPercentage
        self.isUpgraded = isUpgraded
        self.ownership = ownership
        self.quantity = quantity
        self.offer = offer
        self.appAccountToken = appAccountToken
        self.environment = environment
        self.subscriptionGroupID = subscriptionGroupID
        self.signedRepresentation = signedRepresentation
    }
}
