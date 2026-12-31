# ``NamusKitListingsNostr``

NamusKitListings' service seam over Nostr relays, composed from the kits' generic parts: listings as classified
listings in an area of posts, their photos on Blossom hosts, saved listings as a private list, and decisions as the
operator's labels, through NamusKitModerationNostr's operator feed.

## Overview

A ``NostrListingService`` is a `ListingService` for an app whose marketplace lives on its own Nostr relay. It adds no
publishing, paging or deletion of its own: it's NamusKitListings' `AreaListingService` over NamusKitPlacesNostr's
`NostrAreaPostService`, with a ``ListingEventCodec`` for the events, NamusKitMediaNostr's `BlossomPhotoHost` for the
photos, the person's bookmark list for their saved listings, and the app's moderation, the operator's feed among it,
for which listings show and the operator's word on each.

```swift
let pool = RelayPool(relays: relays, makeRelay: { url in Relay(url: url, connector: connector) })
let codec = ListingEventCodec(
    format: ListingEventFormat(relayLimits: appRelayLimits),
    categories: catalogue
)
let service = NostrListingService(
    pool: pool,
    signer: LocalSigner(key),
    codec: codec,
    configuration: .init(
        relay: appRelay,
        indexing: ListingIndexing(currencyCode: currencyCode),
        mirrorRelays: publicRelays
    ),
    store: DiskFileStore(
        directory: .applicationSupportDirectory.appending(path: "Listings"),
        protection: .completeUntilFirstUserAuthentication
    ),
    photos: BlossomClient(servers: [photoHost]),
    moderation: .init(policy: visibilityPolicy, feed: operatorFeed, blocks: blockList.reader)
)
```

<doc:ListingsOverNostr> says what each part does, and sets the marketplace up step by step: the relays, the person's
key, the codec sized to the relay's limits, the moderation, and the app's centre over the service.

### A listing as an event

A ``ListingEventCodec`` is the area's codec: it writes a listing as NIP-99's classified listing, kind 30402 by default,
an addressable event its owner signs, and reads one back, another client's too. The area adds the `d` of the listing's
key, the `g` cells of its place from length 3 to 6, the `t` topics of its category's path and a NIP-40 expiry. A
listing's identifier is its event's address, `30402:<owner's key in hex>:<key>`, whose key is 26 characters, so the
address is 97 bytes; its owner is the person the author's key belongs to under the `PersonKeys` the app gives the
service, the key's `npub` by default. A listing is refused before it's signed when its event would be larger than the
app's relay takes, as ``ListingEventFormat`` reads the relay's published limits.

### Sharing a listing

A ``ListingShareLink`` is a listing's address as an `naddr` (NIP-19), with the app's relay as a hint, for the app to put
in a link of its own, such as a universal link. It names whichever version of the listing is newest, so a link shared
once still opens the listing after its owner edits it, and the listing it opens is named by its address, as the service
names it. Only `wss` relays are hints: a link leaves the others out, and drops them from a link written elsewhere.

### Where listings go

A listing goes to the app's relay, and once that relay shows it, to the configuration's mirrors; a mirror's refusal
never fails the change, and a listing the relay holds for review isn't copied. A sale publishes the listing as sold
until the policy's sold lifetime ends, so a relay that ignores deletions shows it sold; a deletion is sent only when
its owner deletes it, pauses it or closes it without a deal. The relays each listing reached are recorded, so its
deletion reaches the app's relay and each of them, even a mirror the app has since dropped, through a relay the pool's
`makeRelay` makes for it; while one of them may take the deletion when it's sent again, as when the pool defers it there
or the relay fails, the delete, the pause or the close stands, as the app's relay has the deletion, and fails as
`ListingsError.serverUnavailable`, which the centre's outbox sends again for that change alone, until that relay has the
same deletion. The app's relay's answer decides each change, as
`NostrAreaPostService` reads it and `AreaListingService` names it: an `invalid:` answer whose rule names a listing's
tag as its field is that field's problem, as ``ListingEventCodec`` lists.

### Photos, saved listings, moderation and reports

- **Photos** go to the first of the `BlossomClient`'s hosts as the person adds them, and a deleted listing's photos are
  deleted from it.
- **Saved listings** are the person's private bookmark list (NIP-51, kind 10003) on the app's relay, made with
  NamusKitNostr's `ListEvent`. A list that doesn't open is never replaced, nor one whose private items another client
  sealed with NIP-04.
- **Moderation.** The service is given the app's ``NostrListingService/Moderation``: NamusKitModeration's
  `VisibilityPolicy`, what the person blocks, and NamusKitModerationNostr's `OperatorFeed`, which the app shares with
  its other lists. A search leaves out each listing the policy hides, a read of another person's that it hides finds
  none, and one behind the operator's warning comes with the warning; the person's own listings all show to them. The
  coarse word the operator put on a listing (NIP-32), "removed", "held" or "warning", as the feed follows it and
  ``ListingModerationLabels`` reads it in the operator's namespace, is the listing's `ListingModeration`, on the
  person's own listings and each listing read that shows: a removal takes the listing down, and held and a warning
  restrict it. A public label carries no reasons, so the decision has none. The relay's answers to a change keep their
  meaning: one it holds for review is in review, and a refusal is a `ListingsError` or a `ListingProblem`, never a
  decision.
- **Reports** go through the app's `ReportDesk` over NamusKitModerationNostr's `NostrReportService`, on a listing's
  `Listing.reportSubject`, `ReportSubject.item` by the listing's address and owned by its owner: none goes through
  the listing service.

### Offers and saved searches

The service answers `ListingsError.unsupported` for offers and saved searches, so nothing of them goes to a relay:

- **Offers** travel in the chat between buyer and seller, as the chat kits' offer part, and both phones work out an
  offer's state from the steps in their chat.
- **Saved searches** stay on the phone: the app keeps them and checks each for new listings when it refreshes in the
  background.

A ``SavedSearchRelayAlerts`` alerts the person sooner, while the app is closed: it keeps a matcher beside the app's
relay watching each saved search whose alerts are on, with only the areas, categories and price bands the matcher
needs, as <doc:ListingsOverNostr#Alerts-while-the-app-is-closed> sets up and <doc:RelaySide> describes from the relay's
side.

Allowances and packages are unsupported too, so their parts of the marketplace stay empty. <doc:RelaySide>
says what the app's relay and photo host do.

## Topics

### Essentials

- <doc:ListingsOverNostr>
- ``NostrListingService``
- ``NostrListingService/Configuration``
- <doc:RelaySide>

### Moderation

- ``NostrListingService/Moderation``
- ``ListingModerationLabels``

### Alerts while the app is closed

- ``SavedSearchRelayAlerts``
- ``SavedSearchRelayAlerts/Policy``

### Events

- ``ListingEventFormat``
- ``ListingEventCodec``

### Sharing

- ``ListingShareLink``
