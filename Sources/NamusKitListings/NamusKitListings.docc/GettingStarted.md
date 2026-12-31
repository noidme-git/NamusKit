# Getting started

Hold the person's side of a marketplace in one centre, reach your backend through one adapter, and keep it fresh.

## Make the centre

Make one ``ListingCenter`` when the person signs in, over the adapter of your backend. What it keeps is the person's
data: their drafts and photos, their own listings and where they are, their offers and saved searches. Keep it in a
store of its own whose files are protected and stay out of backups. `.completeUntilFirstUserAuthentication` lets a
background refresh read them while the phone is locked, after the first unlock:

```swift
import NamusKitCore
import NamusKitListings

let store = DiskFileStore(
    directory: URL.applicationSupportDirectory.appending(path: "Listings"),
    protection: .completeUntilFirstUserAuthentication,
    isExcludedFromBackup: true
)
let center = ListingCenter(service: service, account: person, store: store, log: log)

var registry = Registry()
center.register(into: &registry)  // its step in the app's data wipe, which erases everything it keeps
try await center.start()
```

`start()` reads what the centre kept and sends the changes still on their way. It throws the store's error while
the files can't be read, as before the first unlock: call it again later.

## Keep it fresh

The snapshot is what the backend last confirmed, with the person's changes on their way applied on top. Read it
again when it may have changed:

```swift
await center.refresh()                      // on sign-in, and on coming back to the foreground
await center.refresh([.offers])             // on a push that says an offer changed
await center.refresh([.categories, .packages])  // before the posting form opens, if the catalogue is old
```

A part that fails keeps the copy held, and ``ListingCenter/refresh(_:)`` returns each part's error for the app to
show or ignore. Follow the snapshot with ``ListingCenter/snapshots()`` and show it as it comes.

## Photos

Prepare each photo before it's added, so it carries no metadata, location included, and fits the policy's
``ListingCenter/Policy/maximumPhotoByteCount``. NamusKitMedia's `PhotoProcessor` does both:

```swift
let prepared = try await PhotoProcessor().prepare(.data(picked))
let photo = try await center.addPhoto(
    prepared.image.data, contentType: prepared.image.format.mimeType, to: draft.id
)
```

The upload starts at once, through the outbox, and ``ListingsSnapshot/write(for:)`` with
``ListingWrite/Target/photo(_:)`` says how it goes until the draft's photo has its address. Submitting waits for the
uploads still running, and queues again any that failed; to drop one, remove the photo from the draft.

Photos are uploaded as they're added, so posting is quick: a photo of a draft not posted yet sits on the backend's
photo host until it's removed from the draft or the draft is discarded, which deletes the uploaded copies.

## Packages bought in the app

A package sold through the App Store is redeemed with the backend once the store's transaction is verified. Give
NamusKitPurchases' `PurchaseCenter` a handler that redeems it, keyed from the transaction, so a transaction handled
twice grants once. The store's transaction is finished only when the handler returns:

```swift
let purchases = PurchaseCenter(marketplace: AppStoreMarketplace()) { event in
    guard case .purchased(let purchase) = event,
          let package = await center.snapshot.packages.first(where: { $0.storeProductID == purchase.productID }),
          let key = ListingWrite.ID(rawValue: "store-\(purchase.id)") else { return }
    _ = try await center.redeem(PackageOrder(
        packageID: package.id,
        listingID: listingBeingBoosted,
        paymentProof: purchase.signedRepresentation,
        key: key
    ))
}
```

When ``ListingCenter/redeem(_:)`` throws, the handler throws too, the transaction stays unfinished, and it's handled
again later. Before the person posts, ``ListingCenter/allowanceChoice(for:in:regionCode:)`` says which allowance a new
listing would use, counting the listings on their way, or which package it needs.

## Saved-search alerts

``ListingCenter/checkSavedSearches()`` finds the new listings that match each saved search whose alerts are due, by
its ``SavedSearch/alerts`` and the policy's ``ListingCenter/Policy/alertSchedule``. Run it from the app's background
refresh, so the person hears of new listings while the app is closed, and tell them in the app's own words, through
NamusKitNotifications' `Notifier`:

```swift
import BackgroundTasks
import NamusKitListings
import NamusKitNotifications
import SwiftUI

@main
struct MarketApp: App {
    let center: ListingCenter
    let notifier: Notifier

    var body: some Scene {
        WindowGroup { RootView() }
            .backgroundTask(.appRefresh("saved-searches")) {
                Self.scheduleRefresh()  // asks for the next one first
                for await alert in await center.checkSavedSearches() {
                    let id = "saved-search-" + alert.search.id.rawValue
                    _ = try? await notifier.schedule(Self.content(of: alert), id: id)  // a newer alert replaces it
                }
            }
    }

    /// The app's own words for an alert: the search's name, and how many listings are new.
    static func content(of alert: SavedSearchAlert) -> NotificationContent {
        NotificationContent(
            title: alert.search.name,
            body: String(localized: "\(alert.listings.count) new listings"),
            threadIdentifier: "saved-search-" + alert.search.id.rawValue,
            userInfo: ["savedSearch": .string(alert.search.id.rawValue)]
        )
    }

    /// Asks the system to wake the app again in a while; it decides when.
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: "saved-searches")
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
```

List the identifier under `BGTaskSchedulerPermittedIdentifiers` in the app's Info.plist, with the `fetch` background
mode, and call `scheduleRefresh()` once at launch too. The system gives a refresh a short time: when it ends, the task
is cancelled, which stops the check, and the searches left stay due for the next one. A listing alerts once: it's
never in a later alert of the same search. When the person opens the alert, ``ListingCenter/markViewed(_:)`` with the
search's identifier from the notification's user info counts its listings as seen.

A search's settings offer how often it alerts, in the words of NamusKitListingsUI's `ListingWords`: Off, As they
come, Daily or Weekly. A search's name and its listings are the person's data: don't log them.

## An adapter over your own HTTP API

A backend of the app's own answers through an adapter of ``ListingService`` over NamusKitAPI's `APIClient`, with one
`Endpoint` per call. Each change carries a key, a ``ListingWrite/ID``: send it as an `Idempotency-Key` header, and
mark the endpoint idempotent, so the client may send it again after a lost answer:

```swift
import NamusKitAPI
import NamusKitListings

struct HTTPListingService: ListingService {
    let client: APIClient

    func categories() async throws(ListingsError) -> [ListingCategory] {
        try await send(Endpoint(path: "categories"))
    }

    func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        try await send(Endpoint(path: "listings/\(id.rawValue)"))
    }

    func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await send(write(.post, "categories/\(category.rawValue)/listings", content, key: key))
    }

    // The other calls follow the same pattern. Those the backend doesn't have can be left out: their default answers
    // ListingsError.unsupported, and that part of the marketplace stays empty.

    private func write<Body: Encodable & Sendable, Response: Decodable>(
        _ method: HTTPMethod,
        _ path: RequestPath,
        _ body: Body,
        key: ListingWrite.ID
    ) -> Endpoint<Response> {
        var endpoint = Endpoint<Response>(
            method: method, path: path, headers: ["Idempotency-Key": key.rawValue], body: .json(body)
        )
        endpoint.isIdempotent = true
        return endpoint
    }

    private func send<Response>(_ endpoint: Endpoint<Response>) async throws(ListingsError) -> Response {
        do throws(APIError) {
            return try await client.send(endpoint)
        } catch {
            throw ListingsError(error)
        }
    }
}
```

The adapter maps the client's errors onto ``ListingsError`` in one place, and logs its transport's details itself:

| APIError | ListingsError |
|---|---|
| `connectionFailed`, `timedOut`, `routeUnavailable`, `cancelled` | ``ListingsError/networkUnavailable`` |
| `credentialUnavailable`, `signingFailed`, status 401 | ``ListingsError/unauthorized`` |
| status 403 | ``ListingsError/notAllowed`` |
| status 404 | ``ListingsError/notFound`` |
| status 409 | ``ListingsError/conflict`` |
| status 422 | ``ListingsError/invalid(_:)``, with the problems read from the answer's body |
| status 429 | ``ListingsError/rateLimited(retryAfter:)``, with the error's `retryAfter` |
| status 500 to 599 | ``ListingsError/serverUnavailable`` |
| `decodingFailed`, `responseTooLarge` | ``ListingsError/malformed`` |
| anything else | ``ListingsError/unexpected`` |

```swift
extension ListingsError {
    init(_ error: APIError) {
        switch (error, error.statusCode) {
        case (.connectionFailed, _), (.timedOut, _), (.routeUnavailable, _), (.cancelled, _):
            self = .networkUnavailable
        case (.credentialUnavailable, _), (.signingFailed, _), (_, 401?): self = .unauthorized
        case (_, 403?): self = .notAllowed
        case (_, 404?): self = .notFound
        case (_, 409?): self = .conflict
        case (.unacceptableStatus(_, let body), 422?): self = .invalid(Self.problems(in: body))
        case (_, 429?): self = .rateLimited(retryAfter: error.retryAfter)
        case (_, let status?) where (500...599).contains(status): self = .serverUnavailable
        case (.decodingFailed, _), (.responseTooLarge, _): self = .malformed
        default: self = .unexpected
        }
    }
}
```

### What the server promises

The kit sends each change once, under its key, and again only after a lost answer. For that to hold, the server:

- keeps each key's answer for at least the centre's ``ListingCenter/Policy/writeLifetime``, a week by default, and
  answers a repeat as it answered the first;
- honours the identifiers the device made for offers, saved searches and photos;
- answers a change it refuses with the status the table gives, and a listing's problems in the body of a 422, each
  with its ``ListingField`` and ``ListingProblem/Kind``.

A server that keeps keys for less time sets a shorter `writeLifetime`, and accepts that a change sent again after a
relaunch past it may happen twice.

## A marketplace on Nostr relays

A marketplace that needs no server of its own beyond a Nostr relay and a Blossom photo host takes
NamusKitListingsNostr's `NostrListingService` in place of an adapter. It's composed from the kits' generic parts: it
posts the person's listings to the app's relay, signed with their key, copies them to the public relays the app names,
and keeps their photos on the photo host. Make it over the app's relay pool, with a codec sized to the limits the relay
publishes, and make the centre over it with the service's owner as its account, in the same store:

```swift
import NamusKitListings
import NamusKitListingsNostr
import NamusKitNostr

let limits = await pool.information(for: relayURL)?.limits ?? .conservative
let service = NostrListingService(
    pool: pool,
    makeRelay: { url in Relay(url: url, log: log) },
    signer: LocalSigner(key),
    codec: ListingEventCodec(format: ListingEventFormat(relayLimits: limits), categories: catalogue),
    configuration: .init(
        relay: relayURL,
        indexing: ListingIndexing(currencyCode: currencyCode),
        mirrorRelays: publicRelays
    ),
    store: store,
    photos: BlossomClient(servers: [photoServerURL], log: log),
    log: log
)
let center = ListingCenter(service: service, account: service.owner, store: store, log: log)

var registry = Registry()
service.register(into: &registry)  // the listings posted here, and the relays each went to
center.register(into: &registry)
try await center.start()
```

Offers travel in the chat between buyer and seller, and saved searches stay on the phone, so the service answers them
``ListingsError/unsupported``; the centre's saved-search alerts work as above. NamusKitListingsNostr's "Listings over
Nostr" article sets the marketplace up step by step: the relay pool and the person's key, the codec, the public relays
listings are copied to and the operator's moderation. To share a listing, NamusKitListingsNostr's `ListingShareLink`
gives its `naddr`, for the app to put in a link of its own.
