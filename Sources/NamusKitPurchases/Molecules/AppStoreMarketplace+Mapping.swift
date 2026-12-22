import Foundation
import StoreKit

// How StoreKit's types become the kit's. StoreKit's kinds are open structs that may gain values, so each mapping
// names the values it knows and chooses the least generous meaning for the rest.

extension MarketplaceProduct {
    /// A product as StoreKit lists it, with whether this person can still take its subscription group's
    /// introductory offer.
    init(_ product: Product, isEligibleForIntroductoryOffer: Bool) {
        var terms: SubscriptionTerms?
        if let subscription = product.subscription {
            terms = SubscriptionTerms(
                groupID: subscription.subscriptionGroupID,
                period: BillingPeriod(subscription.subscriptionPeriod),
                introductoryOffer: subscription.introductoryOffer.flatMap(SubscriptionOffer.init),
                isEligibleForIntroductoryOffer: isEligibleForIntroductoryOffer,
                promotionalOffers: subscription.promotionalOffers.compactMap(SubscriptionOffer.init),
                winBackOffers: subscription.winBackOffers.compactMap(SubscriptionOffer.init)
            )
        }
        self.init(
            id: product.id,
            kind: ProductKind(product.type),
            displayName: product.displayName,
            description: product.description,
            displayPrice: product.displayPrice,
            price: product.price,
            currencyCode: product.priceFormatStyle.currencyCode,
            isFamilyShareable: product.isFamilyShareable,
            subscription: terms
        )
    }
}

extension MarketplaceStorefront {
    /// A storefront as StoreKit reports it.
    init(_ storefront: Storefront) {
        self.init(id: storefront.id, countryCode: storefront.countryCode)
    }
}

extension ProductKind {
    /// A product type; an unknown one is taken as a consumable, which never grants an entitlement.
    init(_ type: Product.ProductType) {
        switch type {
        case .nonConsumable: self = .nonConsumable
        case .autoRenewable: self = .autoRenewableSubscription
        case .nonRenewable: self = .nonRenewingSubscription
        default: self = .consumable
        }
    }
}

extension BillingPeriod {
    /// A subscription period.
    init(_ period: Product.SubscriptionPeriod) {
        let unit: Unit = switch period.unit {
        case .day: .day
        case .week: .week
        case .month: .month
        case .year: .year
        @unknown default: .day
        }
        self.init(period.value, unit)
    }
}

extension SubscriptionOffer {
    /// A subscription offer; nil for a kind of offer the kit doesn't know, which it doesn't show.
    init?(_ offer: Product.SubscriptionOffer) {
        let kind: Kind
        switch offer.type {
        case .introductory: kind = .introductory
        case .promotional: kind = .promotional
        case .winBack: kind = .winBack
        default: return nil
        }
        let mode: PaymentMode = switch offer.paymentMode {
        case .freeTrial: .freeTrial
        case .payUpFront: .payUpFront
        default: .payAsYouGo
        }
        self.init(
            id: offer.id,
            kind: kind,
            displayPrice: offer.displayPrice,
            price: offer.price,
            period: BillingPeriod(offer.period),
            periodCount: offer.periodCount,
            paymentMode: mode
        )
    }
}

extension PurchaseOptions {
    /// StoreKit's options for a purchase with these choices.
    ///
    /// StoreKit takes a win-back offer as the offer itself, not its identifier, so it's looked up in `winBackOffers`,
    /// those the product lists.
    ///
    /// - Parameter winBackOffers: The product's win-back offers.
    /// - Throws: ``PurchaseError/offerUnavailable`` for a win-back offer the product doesn't list.
    func storeKitOptions(
        winBackOffers: [Product.SubscriptionOffer]
    ) throws(PurchaseError) -> Set<Product.PurchaseOption> {
        var options: Set<Product.PurchaseOption> = [.quantity(quantity)]
        if let appAccountToken {
            options.insert(.appAccountToken(appAccountToken))
        }
        switch offer {
        case .promotional(let id, let signature):
            options.formUnion(Product.PurchaseOption.promotionalOffer(id, compactJWS: signature))
        case .winBack(let id):
            guard let winBackOffer = winBackOffers.first(where: { $0.id == id }) else { throw .offerUnavailable }
            options.insert(.winBackOffer(winBackOffer))
        case nil:
            break
        }
        return options
    }
}

extension Purchase {
    /// A transaction, verified or not, with the signed form StoreKit received it in: whether it verified is kept
    /// beside it, in a ``Verification``.
    init(_ transaction: Transaction, signedRepresentation: String) {
        self.init(
            id: transaction.id,
            originalID: transaction.originalID,
            productID: transaction.productID,
            productKind: ProductKind(transaction.productType),
            purchaseDate: transaction.purchaseDate,
            signedDate: transaction.signedDate,
            expirationDate: transaction.expirationDate,
            revocationDate: transaction.revocationDate,
            revocationPercentage: transaction.revocationPercentage,
            isUpgraded: transaction.isUpgraded,
            ownership: transaction.ownershipType == .familyShared ? .familyShared : .purchased,
            quantity: transaction.purchasedQuantity,
            offer: transaction.offer.flatMap(Offer.init),
            appAccountToken: transaction.appAccountToken,
            environment: Environment(transaction.environment),
            subscriptionGroupID: transaction.subscriptionGroupID,
            signedRepresentation: signedRepresentation
        )
    }
}

extension Purchase.Offer {
    /// A transaction's offer; nil for a kind the kit doesn't know.
    init?(_ offer: Transaction.Offer) {
        let kind: Purchase.OfferKind
        switch offer.type {
        case .introductory: kind = .introductory
        case .promotional: kind = .promotional
        case .code: kind = .code
        case .winBack: kind = .winBack
        default: return nil
        }
        self.init(kind: kind, id: offer.id)
    }
}

extension Purchase.Environment {
    /// The environment that signed a transaction; an unknown one is taken as the sandbox, never as real money.
    init(_ environment: AppStore.Environment) {
        switch environment {
        case .production: self = .production
        case .xcode: self = .localTesting
        default: self = .sandbox
        }
    }
}

extension GroupSubscription.State {
    /// A renewal state; an unknown one is taken as expired, which grants nothing.
    init(_ state: Product.SubscriptionInfo.RenewalState) {
        switch state {
        case .subscribed: self = .subscribed
        case .inGracePeriod: self = .inGracePeriod
        case .inBillingRetryPeriod: self = .inBillingRetry
        case .revoked: self = .revoked
        default: self = .expired
        }
    }
}

extension GroupSubscription.Renewal {
    /// A subscription's renewal details.
    init(_ info: Product.SubscriptionInfo.RenewalInfo) {
        self.init(
            willAutoRenew: info.willAutoRenew,
            nextProductID: info.autoRenewPreference,
            renewalDate: info.renewalDate,
            expirationReason: info.expirationReason.map(GroupSubscription.ExpirationReason.init),
            isInBillingRetry: info.isInBillingRetry,
            gracePeriodExpirationDate: info.gracePeriodExpirationDate,
            eligibleWinBackOfferIDs: info.eligibleWinBackOfferIDs
        )
    }
}

extension GroupSubscription.ExpirationReason {
    /// Why a subscription expired.
    init(_ reason: Product.SubscriptionInfo.RenewalInfo.ExpirationReason) {
        switch reason {
        case .autoRenewDisabled: self = .cancelled
        case .billingError: self = .billingError
        case .didNotConsentToPriceIncrease: self = .priceIncreaseNotAccepted
        case .productUnavailable: self = .productUnavailable
        default: self = .other
        }
    }
}

extension PurchaseError {
    /// What a StoreKit call threw, as this kit's error.
    init(_ error: any Error) {
        switch error {
        case let error as PurchaseError:
            self = error
        case let error as StoreKitError:
            self.init(error)
        case let error as Product.PurchaseError:
            self.init(error)
        case let error as Transaction.RefundRequestError:
            self.init(error)
        case is URLError:
            self = .networkUnavailable
        case is CancellationError:
            self = .cancelled
        default:
            let nsError = error as NSError
            self = .unexpected(domain: nsError.domain, code: nsError.code)
        }
    }

    private init(_ error: StoreKitError) {
        switch error {
        case .userCancelled: self = .cancelled
        case .networkError: self = .networkUnavailable
        case .notAvailableInStorefront: self = .productUnavailable
        case .unknown: self = .marketplaceUnavailable
        case .notEntitled, .unsupported, .invalidPresentationContext: self = .unsupported
        case .systemError(let underlying):
            let nsError = underlying as NSError
            self = .unexpected(domain: nsError.domain, code: nsError.code)
        @unknown default: self = .marketplaceUnavailable
        }
    }

    private init(_ error: Transaction.RefundRequestError) {
        switch error {
        case .duplicateRequest: self = .refundAlreadyRequested
        case .failed: self = .marketplaceUnavailable
        case .ineligible: self = .refundNotAllowed
        @unknown default: self = .marketplaceUnavailable
        }
    }

    private init(_ error: Product.PurchaseError) {
        switch error {
        case .invalidQuantity: self = .invalidQuantity
        case .productUnavailable: self = .productUnavailable
        case .purchaseNotAllowed: self = .paymentsNotAllowed
        case .ineligibleForOffer, .invalidOfferIdentifier, .invalidOfferPrice, .invalidOfferSignature,
             .missingOfferParameters:
            self = .offerUnavailable
        case .paymentMethodBindingConfigurationRequired: self = .marketplaceUnavailable
        @unknown default: self = .marketplaceUnavailable
        }
    }
}
