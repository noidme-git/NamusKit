# ``NamusKitPurchases``

In-app purchases through StoreKit 2: products, purchases, subscriptions and entitlements, with no server.

## Overview

An app holds one ``Purchases``, which works through a ``Marketplace``: ``AppStoreMarketplace`` in the app, and
``InMemoryMarketplace`` in tests and previews. ``Purchases`` holds to the rules that keep purchases safe whichever
marketplace it's given: only purchases whose signature verified on the device grant anything, each is delivered
before it's finished, the listener for purchases that arrive outside the app's own requests starts once, and the
person's ``Entitlements`` come from the device's signed record, never from a server.

Every failure is a ``PurchaseError`` whose cases say what went wrong, such as payments restricted on the device or an
offer the person can't use. ``PurchaseError/isRetryable`` says whether trying again later might help.

Give ``Purchases`` the app's NamusKitCore `Log` to see what happens: it writes under the "purchases" category, naming
products by identifier and purchases by a redacted token, never by who bought them.

## Getting started

### Start at launch

Start listening as early as possible, so renewals, refunds and purchases made on another device arrive as soon as
they happen. Deliver what consumables buy in the `deliver` closure, keyed by the purchase's identifier, since a
purchase can be delivered again after a crash:

```swift
import NamusKitPurchases

let purchases = Purchases(marketplace: AppStoreMarketplace(log: log), log: log) { purchase in
    if purchase.productID == "com.example.coins.100" {
        try await wallet.addCoins(100 * purchase.quantity, forPurchase: purchase.id)
    }
}
await purchases.start()
```

### Show products and buy one

```swift
let products = try await purchases.products(for: ["com.example.pro.monthly", "com.example.pro.yearly"])

switch await purchases.purchase(products[0]) {
case .purchased: showThanks()
case .pending: showWaitingForApproval()     // Ask to Buy: it arrives later if approved
case .cancelled: break
case .failed(let error): showError(error)
}
```

### Unlock features

```swift
for await entitlements in await purchases.entitlementUpdates() {
    isPro = entitlements.contains("com.example.pro.monthly")
        || entitlements.contains("com.example.pro.yearly")
}
```

A subscription that runs out arrives as nothing at all, so read the entitlements again when the app returns to the
foreground, with ``Purchases/refreshEntitlements()``.

### Show a subscription's state

```swift
if let subscription = try await purchases.subscription(inGroup: "pro") {
    if subscription.state == .inGracePeriod || subscription.state == .inBillingRetry {
        showFixPaymentBanner()
    }
    willRenew = subscription.renewal?.willAutoRenew ?? false
}
```

### Restore, refunds and offer codes

Offer ``Purchases/restore()`` behind a Restore Purchases button only, as it may ask the person to sign in. The
refund and offer code sheets need a window, which the app's interface supplies through
``AppStoreMarketplace/Sheets``.

### Test with the in-memory marketplace

```swift
@Test func anUnverifiedPurchaseGrantsNothing() async {
    let marketplace = InMemoryMarketplace(products: [pro])
    await marketplace.setPurchaseBehavior(.completeUnverified)
    let purchases = Purchases(marketplace: marketplace)

    #expect(await purchases.purchase(pro) == .failed(.verificationFailed))
    #expect(await purchases.entitlements.isEmpty)
}
```

## Topics

### Purchasing

- ``Purchases``
- ``StoreProduct``
- ``PurchaseOptions``
- ``PurchaseOutcome``
- ``Purchase``

### Entitlements and subscriptions

- ``Entitlements``
- ``Subscription``
- ``SubscriptionTerms``
- ``BillingPeriod``
- ``IntroductoryOffer``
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
