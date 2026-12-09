import Foundation
import StoreKit
import Testing
@testable import NamusKitPurchases

@Suite("StoreKit mappings")
struct StoreKitMappingTests {
    @Test func storeKitErrorsMapToWhatWentWrong() {
        #expect(PurchaseError(StoreKitError.userCancelled) == .cancelled)
        #expect(PurchaseError(StoreKitError.networkError(URLError(.notConnectedToInternet))) == .networkUnavailable)
        #expect(PurchaseError(StoreKitError.notAvailableInStorefront) == .productUnavailable)
        #expect(PurchaseError(StoreKitError.unknown) == .marketplaceUnavailable)
        #expect(PurchaseError(StoreKitError.unsupported) == .unsupported)
    }

    @Test func aMissingEntitlementIsUnsupportedAndNotRetried() {
        let error = PurchaseError(StoreKitError.notEntitled)

        #expect(error == .unsupported)
        #expect(!error.isRetryable)
    }

    @Test func purchaseAndRefundErrorsMapToWhatWentWrong() {
        #expect(PurchaseError(Product.PurchaseError.invalidQuantity) == .invalidQuantity)
        #expect(PurchaseError(Product.PurchaseError.productUnavailable) == .productUnavailable)
        #expect(PurchaseError(Product.PurchaseError.purchaseNotAllowed) == .paymentsNotAllowed)
        #expect(PurchaseError(Product.PurchaseError.ineligibleForOffer) == .offerUnavailable)
        #expect(PurchaseError(Transaction.RefundRequestError.duplicateRequest) == .refundAlreadyRequested)
        #expect(PurchaseError(Transaction.RefundRequestError.failed) == .marketplaceUnavailable)
    }

    @Test func otherErrorsMapByKind() {
        #expect(PurchaseError(URLError(.timedOut)) == .networkUnavailable)
        #expect(PurchaseError(CancellationError()) == .cancelled)
        #expect(PurchaseError(PurchaseError.offerUnavailable) == .offerUnavailable)
        #expect(PurchaseError(NSError(domain: "SomeDomain", code: 7)) == .unexpected(domain: "SomeDomain", code: 7))
    }

    @Test func productTypesMapToKinds() {
        #expect(ProductKind(Product.ProductType.consumable) == .consumable)
        #expect(ProductKind(Product.ProductType.nonConsumable) == .nonConsumable)
        #expect(ProductKind(Product.ProductType.autoRenewable) == .autoRenewableSubscription)
        #expect(ProductKind(Product.ProductType.nonRenewable) == .nonRenewingSubscription)
    }

    @Test func renewalStatesMapToSubscriptionStates() {
        typealias RenewalState = Product.SubscriptionInfo.RenewalState
        #expect(GroupSubscription.State(RenewalState.subscribed) == .subscribed)
        #expect(GroupSubscription.State(RenewalState.inGracePeriod) == .inGracePeriod)
        #expect(GroupSubscription.State(RenewalState.inBillingRetryPeriod) == .inBillingRetry)
        #expect(GroupSubscription.State(RenewalState.expired) == .expired)
        #expect(GroupSubscription.State(RenewalState.revoked) == .revoked)
    }

    @Test func environmentsMapAndNoneIsTakenAsRealMoneyByMistake() {
        #expect(Purchase.Environment(AppStore.Environment.production) == .production)
        #expect(Purchase.Environment(AppStore.Environment.sandbox) == .sandbox)
        #expect(Purchase.Environment(AppStore.Environment.xcode) == .localTesting)
        #expect(Purchase.Environment(AppStore.Environment(rawValue: "SomethingNew")) == .sandbox)
    }
}
