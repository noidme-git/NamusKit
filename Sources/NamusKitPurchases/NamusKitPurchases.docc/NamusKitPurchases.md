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
answers under "purchases.app-store", at debug. Products, purchases, offers and subscription groups appear only as
redacted tokens, never with who bought them, what they paid, an offer's signature, a purchase's signed form or the
person's country.

## Getting started

### Start at launch

Start listening as early as possible, so renewals, refunds and purchases made on another device arrive as soon as
they happen. Give the person what a consumable buys when it's purchased, and take it back when it's refunded. Record
per purchase whether the app has given what it bought, since a purchase can be handled again after a crash, and a
refund the App Store reverses arrives as a purchase again:

```swift
import NamusKitPurchases

let purchaseCenter = PurchaseCenter(marketplace: AppStoreMarketplace(log: log), log: log) { event in
    switch event {
    case .purchased(let purchase) where purchase.productID == "com.example.coins.100":
        try await wallet.addCoins(100 * purchase.quantity, forPurchase: purchase.id)
    case .revoked(let purchase) where purchase.productID == "com.example.coins.100":
        try await wallet.removeCoins(forPurchase: purchase.id, percentage: purchase.revocationPercentage ?? 100)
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
case .scheduled: showChangeStartsAtRenewal()  // a downgrade: it starts when the subscription renews
case .pending: showWaitingForApproval()       // Ask to Buy: it arrives later if approved
case .cancelled: break
case .failed(let error): showError(error)
}
```

Load the products again when the person's storefront changes, as their prices and whether they're sold at all
belong to the storefront:

```swift
for await _ in await purchaseCenter.storefrontUpdates() {
    products = try await purchaseCenter.products(for: productIDs)
}
```

### Unlock features

```swift
for await entitlements in await purchaseCenter.entitlementUpdates() {
    isPro = entitlements.contains("com.example.pro.monthly")
        || entitlements.contains("com.example.pro.yearly")
}
```

While started, the purchase center reads the entitlements again when a subscription period ends, and when the App
Store reports a change of a subscription's state, such as a billing grace period ending, so the loop hears of a
renewal, an expiry or the end of a grace period when it comes. A subscription in a billing grace period still counts.
Read the entitlements again when the app returns to the foreground too, with
``PurchaseCenter/refreshEntitlements()``, to catch up on what changed while it wasn't running.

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

### Offers

The introductory offer needs no choice: the App Store applies it to a person who's eligible. Buy with a promotional
offer, signed for this person by the app's server, or with a win-back offer the person's subscription lists:

```swift
let signature = try await server.signOffer("loyal", for: product.id)
let options = PurchaseOptions(offer: .promotional(id: "loyal", signature: signature))
let outcome = await purchaseCenter.purchase(product, options: options)

if let offerID = subscription.renewal?.eligibleWinBackOfferIDs.first {
    let outcome = await purchaseCenter.purchase(product, options: PurchaseOptions(offer: .winBack(id: offerID)))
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

## Edge cases

The kit was checked against the edge cases that apps selling through StoreKit meet in production, case by case, with
Apple's StoreKit 2 documentation as the reference. How the kit handles each case:

- **Refunds and revocations.** A refunded or revoked purchase arrives with ``Purchase/revocationDate``: the kit sends
  ``PurchaseEvent/revoked(_:)``, and the purchase leaves ``Entitlements``. A partial refund, such as one of three
  consumables bought at once, says how much in ``Purchase/revocationPercentage``, and a later refund of a larger
  share goes as another revocation. When StoreKit reports a reversed refund on the device, the purchase arrives again
  without its revocation, and the kit sends ``PurchaseEvent/purchased(_:)`` again. Apple documents the reversal as the
  App Store Server Notification `REFUND_REVERSED`, so an app with a server should handle it there too. Events follow
  the order the App Store signed the reports in, ``Purchase/signedDate``: a report signed before one already handled
  is skipped, so an earlier copy never undoes a later change and each change goes once while the purchase center
  lives. The reports of one purchase are handled one at a time, so its refund never overtakes its purchase.
- **Family Sharing.** A purchase shared by family arrives like any other, with ``Purchase/ownership`` set to
  ``Purchase/Ownership/familyShared``, and grants. When the buyer stops sharing or leaves the family, the App Store
  revokes the shared purchase: it's sent as revoked and leaves the entitlements, while the person's own purchase of
  the same product, if they have one, stays. Between purchases that last as long, ``Entitlements`` keeps the person's
  own, which, unlike a shared one, they can ask a refund for.
- **Renewals, billing retry and grace periods.** Each renewal is a new purchase that arrives through StoreKit's
  updates. While started, the purchase center reads the entitlements again when a subscription period ends, and when
  StoreKit reports a change of a subscription's status, which comes without a purchase: a grace period ending, or
  billing retry starting or stopping. A subscription in a billing grace period still counts, as StoreKit reports it;
  one in billing retry doesn't. ``GroupSubscription/state`` tells them apart, and
  ``GroupSubscription/Renewal/gracePeriodExpirationDate`` says when the grace period ends. Read the entitlements again
  when the app returns to the foreground, to catch up on what changed while it wasn't running.
- **Upgrades, downgrades and crossgrades.** An upgrade starts at once: the lower subscription's purchase arrives
  marked ``Purchase/isUpgraded``, needs nothing from the app, and leaves the entitlements. A downgrade, or a move to
  the same level with a different period, starts at the next renewal: the App Store answers with the current
  subscription's own purchase, and the kit returns ``PurchaseOutcome/scheduled(_:)`` rather than a purchase of the
  wrong product. ``GroupSubscription/Renewal/nextProductID`` shows what the subscription renews as, and the new
  subscription arrives as a purchase when it starts.
- **Introductory, promotional, win-back and offer code offers.** The App Store applies the introductory offer by itself
  to a person who's eligible, and ``SubscriptionTerms/isEligibleForIntroductoryOffer`` says whether they are, so load
  the products again after a purchase. A promotional offer goes with
  ``PurchaseOptions/Offer/promotional(id:signature:)`` and a signature from the app's server, and a win-back offer
  with ``PurchaseOptions/Offer/winBack(id:)``, for one the person's subscription lists in
  ``GroupSubscription/Renewal/eligibleWinBackOfferIDs``. The purchase center turns down an offer the product doesn't
  list before asking. Offer codes, and win-back offers redeemed in the App Store, arrive through the updates. Every
  purchase made with an offer carries it in ``Purchase/offer``.
- **Ask to Buy.** A purchase waiting for approval ends as ``PurchaseOutcome/pending``. Approved, it arrives through the
  updates, or at the next start if the app was closed, and is handled like any other. Declined, nothing arrives, so
  don't wait for it.
- **Purchases that arrive while the app is closed.** ``PurchaseCenter/start()`` listens for StoreKit's updates and
  handles every purchase left unfinished, so renewals, refunds, approved requests and purchases made on other devices
  aren't missed, and a purchase reported both ways is handled once. Call it as early as possible at launch.
- **A purchase interrupted by the app ending.** Each purchase goes to `handle` before it's finished. If the app ends
  in between, or `handle` throws, it stays unfinished and is handled again at the next start or restore. So over the
  app's life an event can go again: record per purchase what the app gave.
- **A purchase the App Store interrupts.** When the person must act outside the app first, such as accept new terms
  or update a payment method, the purchase ends as cancelled or failed, and the completed purchase arrives later
  through the updates.
- **A second tap.** A second purchase of a product while one is under way fails with
  ``PurchaseError/purchaseInProgress``, without opening a second payment sheet.
- **Restore.** ``PurchaseCenter/restore()`` syncs with the App Store, which may ask the person to sign in, then
  reads the entitlements again and handles the purchases left unfinished. StoreKit keeps purchases current without
  it, so offer it only behind a Restore Purchases button.
- **Storefront changes.** The storefront can change while the app runs, and with it which products are sold and at
  what price. While started, the purchase center hears each change and passes it on through
  ``PurchaseCenter/storefrontUpdates()``, the same storefront reported again being no change: load the products again
  then. ``AppStoreMarketplace`` keeps with each product it loaded the storefront it was loaded in, and loads a product
  again before buying it when the storefront has changed since, whether or not anyone listens for the change.
- **Non-renewing subscriptions bought again.** StoreKit's current entitlements hold only the latest purchase of each
  non-renewing subscription, and none when that one was refunded. ``AppStoreMarketplace`` reads every one from the
  transaction history StoreKit keeps on the device, so a pass bought again while one still runs keeps its time in
  ``Entitlements/nonRenewingPurchases``, even when the later one is refunded. It reads the whole history at its first
  read and after a restore, and otherwise only the histories of the passes it has met, so a long history isn't read
  again at each read.
- **Sandbox versus production.** Each purchase carries the environment that signed it in ``Purchase/environment``:
  production in an App Store build, the sandbox in development and TestFlight builds, and local testing for a StoreKit
  configuration run from Xcode. An environment the kit doesn't know is taken as the sandbox, never as real money. An
  app that sends purchases to its own server can keep test purchases apart by it, but mustn't reject them by it alone:
  App Review buys in the sandbox with the release build, and an app whose server turns those purchases down fails
  review.
- **Clock skew.** The marketplace decides what's current at each read. The device clock only ends a subscription that
  was running at the read, when its period ends by that clock, and the next read restores one the clock ended too
  early: a clock set ahead doesn't cut off a subscription StoreKit still reports, and a clock set back never extends
  one past the next read. A new purchase whose period has already ended by the device clock is logged as a warning.
- **Unverified signatures.** A purchase whose signature doesn't verify on the device grants nothing, is never handed
  to the app or finished, and is logged; it stays unfinished.
- **A purchase sent to the app's server.** The kit verifies a purchase's signature on the device, so its fields can
  be trusted there, but a server can't trust what an app tells it. Send the server ``Purchase/signedRepresentation``,
  the purchase as the App Store signed it, and verify it there: its signature, a certificate chain that leads to
  Apple's root, the app's bundle identifier and the environment. Or look the purchase up by ``Purchase/id`` with the
  App Store Server API.

What the kit leaves to the app: a consumable refunded while the app is closed is known only when StoreKit sends it
through the updates, as the kit keeps no record of its own and has no server for the App Store's notifications. And
the kit doesn't decide how long a non-renewing subscription lasts.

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
- ``SubscriptionOffer``
- ``BillingPeriod``
- ``ProductKind``

### Marketplaces

- ``Marketplace``
- ``AppStoreMarketplace``
- ``InMemoryMarketplace``
- ``MarketplaceStorefront``
- ``Verification``
- ``PurchaseResponse``
- ``RefundRequestOutcome``

### Errors

- ``PurchaseError``
