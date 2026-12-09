# ``NamusKitPurchases``

In-app purchases through StoreKit 2: products, purchases, subscriptions and entitlements, with no server.

## Overview

An app holds one ``PurchaseCenter``, which works through a ``Marketplace``: ``AppStoreMarketplace`` in the app, and
``InMemoryMarketplace`` in tests and previews. ``PurchaseCenter`` holds to the rules that keep purchases safe
whichever marketplace it's given: only purchases whose signature verified on the device grant anything, each goes to
the app as a ``PurchaseEvent`` before it's finished, the listener for purchases that arrive outside the app's own
requests starts once, and the person's ``Entitlements`` come from the device's signed record, never from a server.

Every failure is a ``PurchaseError`` whose cases say what went wrong, such as payments restricted on the device or an
offer the person can't use. ``PurchaseError/isRetryable`` says whether trying again later might help.

Give ``PurchaseCenter`` and ``AppStoreMarketplace`` the app's NamusKitCore `Log` to see what happens: the center
writes under "purchases", with each failure at its level, and the marketplace what it asks StoreKit and how StoreKit
answers under "purchases.app-store", at debug. Products, purchases and subscription groups appear only as redacted
tokens, never with who bought them or what they paid.

## Getting started

### Start at launch

Start listening as early as possible, so renewals, refunds and purchases made on another device arrive as soon as
they happen. Give the person what a consumable buys when it's purchased, and take it back when it's refunded, keyed by
the purchase's identifier, since a purchase can be handled again after a crash:

```swift
import NamusKitPurchases

let purchaseCenter = PurchaseCenter(marketplace: AppStoreMarketplace(log: log), log: log) { event in
    switch event {
    case .purchased(let purchase) where purchase.productID == "com.example.coins.100":
        try await wallet.addCoins(100 * purchase.quantity, forPurchase: purchase.id)
    case .revoked(let purchase) where purchase.productID == "com.example.coins.100":
        try await wallet.removeCoins(forPurchase: purchase.id)
    default:
        break
    }
}
await purchaseCenter.start()
```

### Show products and buy one

```swift
let products = try await purchaseCenter.products(for: ["com.example.pro.monthly", "com.example.pro.yearly"])

switch await purchaseCenter.purchase(products[0]) {
case .purchased: showThanks()
case .pending: showWaitingForApproval()     // Ask to Buy: it arrives later if approved
case .cancelled: break
case .failed(let error): showError(error)
}
```

### Unlock features

```swift
for await entitlements in await purchaseCenter.entitlementUpdates() {
    isPro = entitlements.contains("com.example.pro.monthly")
        || entitlements.contains("com.example.pro.yearly")
}
```

While started, the purchase center reads the entitlements again when a subscription period ends, so the loop hears
of a renewal or an expiry when it comes. A subscription in a billing grace period still counts: only the App Store
knows when the grace period ends, so read the entitlements again when the app returns to the foreground, with
``PurchaseCenter/refreshEntitlements()``.

A non-renewing subscription lasts as long as the app decides, so it's never in ``Entitlements/contains(_:)``: work out
the time bought from ``Entitlements/nonRenewingPurchases``.

### Show a subscription's state

```swift
if let subscription = try await purchaseCenter.subscription(inGroup: "pro") {
    if subscription.state == .inGracePeriod || subscription.state == .inBillingRetry {
        showFixPaymentBanner()
    }
    willRenew = subscription.renewal?.willAutoRenew ?? false
}
```

### Restore, refunds and offer codes

Offer ``PurchaseCenter/restore()`` behind a Restore Purchases button only, as it may ask the person to sign in. The
refund and offer code sheets need a window, which the app's interface supplies through
``AppStoreMarketplace/Sheets``.

### Test with the in-memory marketplace

```swift
@Test func anUnverifiedPurchaseGrantsNothing() async {
    let marketplace = InMemoryMarketplace(products: [pro])
    await marketplace.setPurchaseBehavior(.completeUnverified)
    let purchaseCenter = PurchaseCenter(marketplace: marketplace)

    #expect(await purchaseCenter.purchase(pro) == .failed(.verificationFailed))
    #expect(await purchaseCenter.entitlements.isEmpty)
}
```

## Topics

### Purchasing

- ``PurchaseCenter``
- ``MarketplaceProduct``
- ``PurchaseOptions``
- ``PurchaseOutcome``
- ``PurchaseEvent``
- ``Purchase``

### Entitlements and subscriptions

- ``Entitlements``
- ``GroupSubscription``
- ``SubscriptionTerms``
- ``BillingPeriod``
- ``SubscriptionOffer``
- ``ProductKind``

### Marketplaces

- ``Marketplace``
- ``AppStoreMarketplace``
- ``InMemoryMarketplace``
- ``Verification``
- ``PurchaseResponse``
- ``RefundRequestOutcome``

### Errors

- ``PurchaseError``
