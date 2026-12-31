# Listings over Nostr

Run a marketplace on Nostr relays and Blossom photo hosts with ``NostrListingService``, composed from the kits' generic
parts, and wire it into an app.

## Overview

``NostrListingService`` is NamusKitListings' `ListingService` for a marketplace that needs no server of its own beyond a
relay and a photo host. It has no publishing, paging, deletion or photo hosting of its own: each of those has one owner
among the kits, and the service puts them together with the app's choices. The app's screens talk to a `ListingCenter`
over it, so they name no backend.

### The parts

| Part | Kit | What it does for listings |
|---|---|---|
| `AreaListingService` | NamusKitListings | the marketplace over area posts: a listing's address made from the change that created it, the owner's moves, searches matched on the device, a journal of the person's own listings, and photos prepared before they go up and taken down once nothing shows them |
| `NostrAreaPostService` | NamusKitPlacesNostr | the posts on relays: each event written with its key, cells, topics, labels and expiry, signed as it's sent and sent again the same until the relays have it, copied to the mirrors, and recorded where it went, for its deletion |
| ``ListingEventCodec`` | NamusKitListingsNostr | a listing's own part of its event, a classified listing (NIP-99) by default, within the app's relay's limits, and the field of the listing each field of the event carries |
| `BlossomPhotoHost` | NamusKitMediaNostr | photos on the app's Blossom servers, each upload signed with the person's key |
| saved listings | NamusKitListingsNostr, over NamusKitNostr's `ListEvent` | the person's private bookmark list (NIP-51), sealed to their own key |
| the operator's labels | NamusKitModerationNostr's `OperatorFeed`, read by ``ListingModerationLabels`` | the coarse word (NIP-32) the operator put on a listing, "removed", "held" or "warning", as its decision, and with NamusKitModeration's `VisibilityPolicy` and the person's blocks, which listings a person sees |
| ``SavedSearchRelayAlerts`` | NamusKitListingsNostr, over NamusKitPlacesNostr's `AreaWatchRegistrar` | the person's saved searches whose alerts are on, each kept as a watch with a matcher beside the relay, so they alert while the app is closed |

One signer, the person's, signs all they send: their listings, their list and their photo uploads, so what they post is
theirs to take down.

On its way out, a listing the centre has checked against its category's schema goes from the centre's outbox to the
service, under its change's key. `AreaListingService` makes its address from the key and files it in its place's cells;
`NostrAreaPostService` has the codec write the listing's part of the event, and its transport signs the event and sends
it to the app's relay, whose answer decides the change; once that relay has it, copies go to the mirrors. On its way in,
a page of events from the app's relay is read back checked, each event the codec reads becomes a listing, and
`AreaListingService` matches each against the person's search on the device.

### What the app decides

Each choice that belongs to an app comes in as a parameter, and the kits' defaults stand for the rest:

| The app's choice | Given as | By default |
|---|---|---|
| its relay, whose answer decides each change | ``NostrListingService/Configuration/relay`` | none: it's required |
| public relays each listing is copied to | ``NostrListingService/Configuration/mirrorRelays`` | none |
| which listings show, and the operator's word on each | the service's `moderation`, a ``NostrListingService/Moderation``: the app's `VisibilityPolicy`, the person's blocks, and the `OperatorFeed` with the operator's pinned keys and namespace | none: every listing shows as its owner published it |
| who people are by their keys: the service's owner, each listing's owner and whose listings are the person's own | the service's `people`, NamusKitNostr's `PersonKeys`, the mapping the app's other kits take | `PersonKeys.npub`: a person's ID is their key's `npub` |
| the answer for a listing held for review | ``NostrListingService/Configuration/heldAnswer`` | `restricted: held …` |
| the marketplace's currency, the only one prices are searched and ordered in, and its price bands | ``NostrListingService/Configuration/indexing`` | none: it's required; `ListingIndexing`'s standard bands unless the app gives its own |
| lifetimes, pages and how photos are prepared | ``NostrListingService/Configuration/policy`` | `AreaListingService.Policy.standard` |
| the listings' kind and label namespace, and the relay's limits | ``ListingEventFormat`` | kind 30402, "ugc", 32 KiB |
| the catalogue | ``ListingEventCodec/categories`` | none: it's required |
| the photo servers | the `BlossomClient` | none: a marketplace without photos |
| a matcher that alerts while the app is closed, the watches' key, and the pass it pushes with | a ``SavedSearchRelayAlerts`` and its `AreaWatchRegistrar` | none: saved searches alert only from the app's background refresh |

### Connect to the relays

The steps below set the marketplace up in an app. The person's key signs everything they publish; keep it in the app's
secret store, as NamusKitNostr's Getting Started shows. Put the app's relay and the public relays in a pool, with a
fetcher that reads what each relay publishes about itself as the pool starts. The app's relay serves a person's bookmark
list only to them, after a login (NIP-42), so give it the person's key to present; public relays get none:

```swift
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitNostr

let signer = LocalSigner(key)
let pool = RelayPool(
    relays: [
        Relay(
            url: relayURL,
            credentials: [RelayCredential(signer: signer)],
            configuration: .init(challengeTimeout: .seconds(2)),
            log: log
        ),
        Relay(url: mirrorURL, log: log),
    ],
    information: RelayInformationFetcher(log: log),
    makeRelay: { url in Relay(url: url, log: log) },
    log: log
)
await pool.start()
```

The pool's `makeRelay` reaches a relay it no longer has, such as a public relay the app has since dropped, so a
listing's deletion still goes everywhere the listing went: make each relay as the pool's are made, on the same network
route.

### Write listings within the relay's limits

Make the codec with the marketplace's catalogue and a format sized to what the app's relay publishes of its limits:

```swift
let limits = await pool.information(for: relayURL)?.limits ?? .conservative
let codec = ListingEventCodec(format: ListingEventFormat(relayLimits: limits), categories: catalogue)
```

A listing the relay wouldn't take is refused on the phone, before it's signed: details longer than the relay's content
length, or long enough to make the event larger than its message length, as a problem with its details, and an event
its photos and other fields make larger than that without the details as a problem with its photos. A relay that
publishes no message length is held to 32 KiB. Every reader of the app's listings uses the same format, since a reader
finds only the kind it asks for.

### Make the service and the centre

The service and the centre keep their files in directories of their own, so they share one store, protected and kept out
of backups as the person's data. Make the centre as the service's ``NostrListingService/owner``, the person it posts as,
so the person's own listings are theirs to change. Give the service the app's moderation: the `VisibilityPolicy` its
other lists use, the person's `BlockList` reader, and the app's one `OperatorFeed`, with the operator's keys pinned and
its namespace as the operator's configuration names it:

```swift
import NamusKitModeration
import NamusKitModerationNostr

let files = DiskFileStore(
    directory: .applicationSupportDirectory.appending(path: "Listings"),
    protection: .completeUntilFirstUserAuthentication,
    isExcludedFromBackup: true,
    log: log
)
let feed = OperatorFeed(
    pool: pool, operators: operatorKeys, namespace: operatorNamespace, keys: .npub, store: files, log: log
)
let moderation = NostrListingService.Moderation(
    policy: VisibilityPolicy(operators: feed.issuers, namespace: operatorNamespace),
    feed: feed,
    blocks: blockList.reader
)
let indexing = ListingIndexing(currencyCode: currencyCode)
let service = NostrListingService(
    pool: pool,
    signer: signer,
    codec: codec,
    configuration: .init(relay: relayURL, indexing: indexing, mirrorRelays: [mirrorURL]),
    store: files,
    photos: BlossomClient(servers: [photoServerURL], log: log),
    moderation: moderation,
    log: log
)
let center = ListingCenter(service: service, account: service.owner, store: files, log: log)

var registry = Registry()
service.register(into: &registry)  // the listings posted here, the events being sent and where each went
center.register(into: &registry)   // drafts, photos waiting to upload, and changes on their way
feed.register(into: &registry)     // the operator's deny list, kept across launches
await feed.start()
try await center.start()
```

The service only reads the feed: the app follows what it shows, the listings among it as their
`Listing.reportSubject`, the person's own too, and reads them again when the feed's labels change. A search leaves out
each listing the policy hides, and a listing behind the operator's warning comes with it, for the screen to show first.
The coarse word the operator put on a listing, as ``ListingModerationLabels`` reads it, is its `Listing.moderation`,
with no reason, as a public label carries none.

```swift
await feed.follow(Set(shown.map(\.reportSubject)))
for await change in await feed.updates() { refresh(change) }
```

### Report a listing

A listing is reported through the app's `ReportDesk`, over NamusKitModerationNostr's `NostrReportService`, on its
`Listing.reportSubject`: `ReportSubject.item`, by the listing's address, owned by its owner. None goes through the
service. NamusKitListingsUI's `ListingWords.reportCatalogue()` lists the kit's reasons for items, the catalogue the app
falls back on when the operator publishes none, and NamusKitModerationUI's `ReportFiling` files what the person chose
from the listing's menu.

### Saved searches and offers

Neither reaches the app's relay. Saved searches stay on the phone, and the centre checks them for new listings from the
app's background refresh, as NamusKitListings' Getting Started shows; offers travel in the chat between buyer and
seller. The service answers both `ListingsError.unsupported`, as it answers allowances and packages.
<doc:RelaySide> says what the app's relay and photo host do for the marketplace.

### Alerts while the app is closed

The background refresh runs when the system lets it, so a search whose alerts come as listings do can wait hours. A
matcher beside the app's relay alerts sooner: it reads each listing as the relay takes it, and pushes to the phone when
one is what a saved search's watch asks for. A ``SavedSearchRelayAlerts`` keeps the matcher watching each saved search
whose alerts are on. Make it with an `AreaWatchRegistrar` for the matcher, signing with a key of the watches' own,
kept in the app's secret store beside the person's, and sending through the app's private network route (its
`route:`) when the app hides the device's address; and with the app's push pass for the matcher. Give it the saved
searches as they change, and add its step to the data wipe:

```swift
import NamusKitPlacesNostr

let alerts = SavedSearchRelayAlerts(
    registrar: AreaWatchRegistrar(
        endpoint: matcherURL,
        signer: LocalSigner(watchesKey),
        labelNamespace: codec.format.labelNamespace,
        log: log
    ),
    indexing: indexing,
    store: UserDefaultsKeyValueStore(log: log),
    kind: codec.format.kind,
    policy: .init(schedule: center.policy.alertSchedule),
    log: log,
    pushPass: { _ in try await matcherPass() }
)
alerts.register(into: &registry)  // withdraws every watch before the wipe erases anything

// In a task that runs as long as the app does:
for await snapshot in center.snapshots() {
    await alerts.sync(snapshot.savedSearches)
}
```

The alerts take the service's indexing, so a watch asks for what the person's search asks the relay for, and the
centre's alert schedule, so the matcher alerts no more often than the centre would. The pass comes from the app's pass
book, such as NamusKitNotifications' `PushPassBook`, which gives the same pass until it makes a new one. The
registrations the alerts keep in the store are the matcher's: an app that moves to another matcher gives the alerts
another `storeKey`, so every watch is registered there at once rather than as each falls due for renewal.

When the matcher's push wakes the app, check the saved searches as the background refresh does, with
`ListingCenter.checkSavedSearches()`, and tell the person of each alert in the app's own words. The push says only how
many new listings matched: the matcher never words a notification, and the phone applies the whole search, its words,
attributes, prices and distance, to what it finds.

The matcher learns, for each device, the areas its person searches, each as the cells covering it: a search around a
point is covered from the point's cell at the policy's ``SavedSearchRelayAlerts/Policy/snappingLength``, about 1.2 by
0.6 km by default, so the matcher learns that cell and never the point. It learns too the categories and price bands
searched, how often each search may alert, and when each watch is registered, renewed and removed. It never learns a
search's name, words or exact prices. The watches' own key keeps them apart from the person's posts by key only: the
matcher still sees the device's network address on each request, as the relay beside it does on each post, unless the
app sends the requests through a private route, and the push relay, which opens the pass, knows the device it reaches.
The push pass is sealed for the app's push relay, so the matcher hands it on unread. That's why only a search whose
alerts the person turned on is watched.

### Tests and previews

An app's tests and previews give its centre NamusKitListings' `InMemoryListingService` in place of the service, so they
need no relay, photo host or network.

### Logs

The service writes under "listings-nostr.saved", and the operator's decisions it reads under
"listings-nostr.moderation", and each part under its own, the operator's feed under "moderation-nostr.feed" with the
log the app gives it:
"listings.area" for the marketplace, with "media.photos" as photos are prepared; "places-nostr.posts" for the posts,
with "nostr.transport" as they're sent; and "media-nostr" for the photo host. The relays, the pool, the fetcher and the
Blossom client write with the log the app gives them, under "nostr.relay", "nostr.pool", "nostr.relay-information" and
"nostr.blossom", and their connections and requests under NamusKitRealtime's and NamusKitAPI's. The alerts write under
"listings-nostr.alerts", and their registrar under "places-nostr.watches", with its requests under "api" and
"api.signing". Each writes counts and codes, and identifiers only redacted: never a listing's words, price or place, a
saved search's name, area or prices, a photo's address or hash, a push pass, a key, or a relay's words.
