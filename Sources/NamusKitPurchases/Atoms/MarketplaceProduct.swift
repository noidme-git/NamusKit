import Foundation

/// Something an app sells, as the marketplace lists it in the person's storefront: its name, description and price.
///
/// Load products with ``PurchaseCenter/products(for:)`` and show them as they are: the name, description and price come
/// from the marketplace, already localised and in the storefront's currency.
public struct MarketplaceProduct: Sendable, Hashable, Identifiable {
    /// The product's identifier, as set up in the marketplace, such as "com.example.pro.monthly".
    public var id: String
    /// What kind of product it is: bought once, used up, or a subscription.
    public var kind: ProductKind
    /// The product's name, localised for the storefront.
    public var displayName: String
    /// What the product gives, localised for the storefront.
    public var description: String
    /// The price, formatted for the storefront, such as "₹99.00" or "$1.99".
    public var displayPrice: String
    /// The price as a number, in the storefront's currency.
    public var price: Decimal
    /// The storefront's currency, as an ISO 4217 code such as "INR" or "USD".
    public var currencyCode: String
    /// Whether a purchase of it is shared with the buyer's family.
    public var isFamilyShareable: Bool
    /// How the subscription renews and the offers it has; nil when the product isn't an auto-renewable subscription.
    public var subscription: SubscriptionTerms?

    /// Creates a product, as a marketplace lists it.
    ///
    /// - Parameters:
    ///   - id: The product's identifier.
    ///   - kind: What kind of product it is.
    ///   - displayName: The product's localised name.
    ///   - description: What the product gives, localised.
    ///   - displayPrice: The price, formatted for the storefront.
    ///   - price: The price as a number.
    ///   - currencyCode: The storefront's ISO 4217 currency code.
    ///   - isFamilyShareable: Whether a purchase is shared with the buyer's family.
    ///   - subscription: How an auto-renewable subscription renews; nil for other products.
    public init(
        id: String,
        kind: ProductKind,
        displayName: String,
        description: String = "",
        displayPrice: String,
        price: Decimal,
        currencyCode: String,
        isFamilyShareable: Bool = false,
        subscription: SubscriptionTerms? = nil
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.description = description
        self.displayPrice = displayPrice
        self.price = price
        self.currencyCode = currencyCode
        self.isFamilyShareable = isFamilyShareable
        self.subscription = subscription
    }
}

/// What kind of product something is, which decides whether a purchase of it lasts.
public enum ProductKind: Sendable, Hashable, CaseIterable {
    /// Used up and bought again, such as credits. A purchase of it never becomes an entitlement: the app delivers it.
    case consumable
    /// Bought once and kept, such as a feature unlock.
    case nonConsumable
    /// Renews by itself each period until the subscriber turns renewal off.
    case autoRenewableSubscription
    /// Lasts for a time the app decides, and doesn't renew by itself.
    case nonRenewingSubscription
}

/// How an auto-renewable subscription renews, and the offers it has.
public struct SubscriptionTerms: Sendable, Hashable {
    /// The subscription group the product belongs to. A person holds at most one subscription per group.
    public var groupID: String
    /// How long each paid period lasts.
    public var period: BillingPeriod
    /// The offer a new subscriber gets, such as a free week, whose ``SubscriptionOffer/kind`` is
    /// ``SubscriptionOffer/Kind/introductory``; nil when there's none. The marketplace applies it by itself to a
    /// person who's eligible.
    public var introductoryOffer: SubscriptionOffer?
    /// Whether this person can still take the introductory offer: a person takes one per subscription group. Load
    /// the products again after a purchase, as it may have changed.
    public var isEligibleForIntroductoryOffer: Bool
    /// The promotional offers the app can present, such as a discount to keep a subscriber. Buy one with
    /// ``PurchaseOptions/Offer/promotional(id:signature:)``, signed by the app's server.
    public var promotionalOffers: [SubscriptionOffer]
    /// The win-back offers set up for people whose subscription lapsed. Which of them a person can take comes with
    /// their subscription, in ``GroupSubscription/Renewal/eligibleWinBackOfferIDs``; buy one with
    /// ``PurchaseOptions/Offer/winBack(id:)``.
    public var winBackOffers: [SubscriptionOffer]

    /// Creates a subscription's terms.
    ///
    /// - Parameters:
    ///   - groupID: The subscription group the product belongs to.
    ///   - period: How long each paid period lasts.
    ///   - introductoryOffer: The offer a new subscriber gets, if any.
    ///   - isEligibleForIntroductoryOffer: Whether this person can still take the introductory offer.
    ///   - promotionalOffers: The promotional offers the app can present.
    ///   - winBackOffers: The win-back offers for people whose subscription lapsed.
    public init(
        groupID: String,
        period: BillingPeriod,
        introductoryOffer: SubscriptionOffer? = nil,
        isEligibleForIntroductoryOffer: Bool = false,
        promotionalOffers: [SubscriptionOffer] = [],
        winBackOffers: [SubscriptionOffer] = []
    ) {
        self.groupID = groupID
        self.period = period
        self.introductoryOffer = introductoryOffer
        self.isEligibleForIntroductoryOffer = isEligibleForIntroductoryOffer
        self.promotionalOffers = promotionalOffers
        self.winBackOffers = winBackOffers
    }
}

/// A length of time a subscription is billed for, such as one month or two weeks.
public struct BillingPeriod: Sendable, Hashable {
    /// The unit a period is counted in.
    public enum Unit: Sendable, Hashable, CaseIterable {
        /// A day.
        case day
        /// A week.
        case week
        /// A month.
        case month
        /// A year.
        case year
    }

    /// How many units the period lasts.
    public var value: Int
    /// The unit it's counted in.
    public var unit: Unit

    /// Creates a period of `value` units.
    ///
    /// - Parameters:
    ///   - value: How many units the period lasts.
    ///   - unit: The unit it's counted in.
    public init(_ value: Int, _ unit: Unit) {
        self.value = value
        self.unit = unit
    }
}

/// An offer that changes a subscription's price for its first periods: the introductory offer a new subscriber gets,
/// a promotional offer the app presents, or a win-back offer for someone whose subscription lapsed.
public struct SubscriptionOffer: Sendable, Hashable {
    /// How an offer reaches the person. Offer codes aren't listed with a product: the person redeems them, and a
    /// purchase made with one says so in its ``Purchase/offer``.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// The offer a new subscriber gets, which the marketplace applies by itself.
        case introductory
        /// An offer the app presents, signed for the person by the app's server.
        case promotional
        /// An offer to win back someone whose subscription lapsed.
        case winBack
    }

    /// How the subscriber pays during the offer.
    public enum PaymentMode: Sendable, Hashable, CaseIterable {
        /// Nothing, for the offer's periods.
        case freeTrial
        /// The offer's price for each of the offer's periods.
        case payAsYouGo
        /// The offer's price once, for all of the offer's periods.
        case payUpFront
    }

    /// The offer's identifier, as set up in the marketplace; nil for an introductory offer, which has none.
    public var id: String?
    /// How the offer reaches the person.
    public var kind: Kind
    /// The offer's price, formatted for the storefront.
    public var displayPrice: String
    /// The offer's price as a number, in the storefront's currency.
    public var price: Decimal
    /// How long each of the offer's periods lasts.
    public var period: BillingPeriod
    /// How many periods the offer lasts.
    public var periodCount: Int
    /// How the subscriber pays during the offer.
    public var paymentMode: PaymentMode

    /// Creates an offer.
    ///
    /// - Parameters:
    ///   - id: The offer's identifier; nil for an introductory offer.
    ///   - kind: How the offer reaches the person, which decides the list of ``SubscriptionTerms`` it belongs in.
    ///   - displayPrice: The offer's price, formatted for the storefront.
    ///   - price: The offer's price as a number.
    ///   - period: How long each of the offer's periods lasts.
    ///   - periodCount: How many periods the offer lasts.
    ///   - paymentMode: How the subscriber pays during the offer.
    public init(
        id: String? = nil,
        kind: Kind,
        displayPrice: String,
        price: Decimal,
        period: BillingPeriod,
        periodCount: Int,
        paymentMode: PaymentMode
    ) {
        self.id = id
        self.kind = kind
        self.displayPrice = displayPrice
        self.price = price
        self.period = period
        self.periodCount = periodCount
        self.paymentMode = paymentMode
    }
}

extension MarketplaceProduct {
    /// Whether buying this product, answered with `purchase`, is a move to it within its subscription group that
    /// starts at the next renewal, such as a downgrade: the answer is then the current subscription's purchase, of
    /// another product in the same group.
    func isChangeAtRenewal(answeredWith purchase: Purchase) -> Bool {
        guard kind == .autoRenewableSubscription, let groupID = subscription?.groupID else { return false }
        return purchase.productID != id && purchase.subscriptionGroupID == groupID
    }

    /// Whether the product lists the offer: a subscription's promotional or win-back offer with its identifier.
    func lists(_ offer: PurchaseOptions.Offer) -> Bool {
        switch offer {
        case .promotional(let id, _): subscription?.promotionalOffers.contains { $0.id == id } ?? false
        case .winBack(let id): subscription?.winBackOffers.contains { $0.id == id } ?? false
        }
    }
}

extension BillingPeriod {
    /// When a period that starts at `date` ends, in the Gregorian calendar in UTC.
    func end(from date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        let component: Calendar.Component = switch unit {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        return calendar.date(byAdding: component, value: value, to: date) ?? date
    }
}
