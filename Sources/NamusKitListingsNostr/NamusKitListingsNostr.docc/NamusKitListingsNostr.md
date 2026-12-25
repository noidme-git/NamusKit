# ``NamusKitListingsNostr``

NamusKitListings' service seam over Nostr relays, with photos on Blossom hosts: listings as addressable events their
owners sign, found by geohash, deleted from every relay they reached, and moderated with labels; saved listings as a
private list.

## Overview

A ``NostrListingService`` is a `ListingService` for an app whose marketplace lives on its own Nostr relay. Each
listing is an addressable event its owner signs, NIP-99's classified listing by default, published to the app's relay
and copied to the public relays the app names. Photos go to Blossom hosts through NamusKitNostr's `BlossomClient`.

```swift
let pool = RelayPool(relays: relays, makeRelay: { url in Relay(url: url, connector: connector) })
let codec = ListingEventCodec(categories: catalogue)
let service = NostrListingService(
    pool: pool,
    signer: LocalSigner(key),
    codec: codec,
    configuration: .init(relay: appRelay, mirrorRelays: publicRelays, moderators: moderatorKeys),
    store: DiskFileStore(
        directory: .applicationSupportDirectory.appending(path: "Listings"),
        protection: .completeUntilFirstUserAuthentication
    ),
    photos: BlossomClient(servers: [photoHost])
)
```

### A listing as an event

A ``ListingEventCodec`` writes a listing as an event in the app's ``ListingEventFormat``, and reads one back. A
listing's identifier is its event's address, `<kind>:<owner's key>:<d>`, so its owner is the event's author and nobody
else can publish under it. The codec checks a listing before it's signed: its owner's address, a state its owner
publishes, a category in the catalogue, photos already uploaded, and the format's size limit. Its documentation lists
the tags: the title, the price and its period, the status, the category's path, the place's geohash cells at the
format's lengths, coarse by default, the photos, the attributes and a NIP-40 expiry.

### Changes, once each

The service signs one event for each change's key and sends that same event again while the change is retried, so a
relay's `duplicate:` answer means it's done. A listing's address comes from the key that created it, so a create sent
again after a relaunch replaces the first. Of two versions of a listing the newer `created_at` wins: a listing's
revision is that date in seconds, and a change is dated at least a second after the version it changes.

The app's relay's answer decides each change; the mirrors' never do:

| The relay's answer | The change |
|---|---|
| OK, or `duplicate:` either way | done |
| a reason that starts with the configuration's held prefix | done, and the listing is in review |
| `rate-limited:` | `ListingsError.rateLimited`, sent again later |
| `auth-required:` | `ListingsError.unauthorized` |
| `error:`, or no answer in time | `ListingsError.serverUnavailable` |
| the connection failed | `ListingsError.networkUnavailable` |
| `restricted:`, `blocked:`, `invalid:`, `pow:` or any other refusal | `ListingsError.notAllowed` |
| none, as the pool deferred it for the relay's health | `ListingsError.serverUnavailable` |

A listing goes to the mirrors once the app's relay shows it, never while it's held, and a mirror's refusal never fails
the change. The relays that may hold each listing, those that took it, said they had it already or didn't answer in
time, are recorded by its address in the service's file store.

### Endings

A deleted listing goes with a NIP-09 deletion of its address and its latest version, with its kind, to every relay
recorded for it and every relay listed now, so it reaches a mirror the app has since dropped, through a relay the pool's
`makeRelay` makes for it. A sold listing goes to all of them as sold first, with an expiry no later than the format's
``ListingEventFormat/soldLifetime``, so a relay that ignores deletions shows it sold, and then its deletion goes to them
all. While a relay that might take a deletion when it's sent again hasn't, after a rate limit, a want of credentials,
its own failure, no answer in time, a failed connection or the pool deferring it there for the relay's health, the
change fails as `ListingsError.serverUnavailable`, so an outbox sends it again, and the same deletion goes to that relay
alone, even after a relaunch. A relay other than the app's that refuses a deletion for good, with `blocked:`,
`restricted:`, `invalid:` or the like, is left out, so it never fails the change. The log names such relays by their
host alone.

### Photos

Each photo goes to the first of the `BlossomClient`'s hosts as the person adds it, with a kind-24242 authorization
signed for that one upload; the client reaches no host it doesn't list. A photo removed before any listing shows it is
deleted with an authorization of its own. Once the app's relay has taken a deleted listing's deletion, its photos are
deleted too, so the copies on relays that ignore deletions lose them; while one is left, the change fails as the
host's failure says, and sending it again deletes only what's left. A photo host keeps one blob for the same bytes, so a
photo whose blob another of the person's listings on the app's relay shows stays, and while those listings can't be
read the photos wait for the change's next attempt. A sold listing keeps its photos for its sold copy.
A photo is public by its hash from its upload until it's deleted, a draft's included.

### Saved listings

The person's saved listings are their private bookmark list (NIP-51, kind 10003) on the app's relay, made with
NamusKitNostr's `ListEvent`: each listing's address in an `a` tag, dated in its fourth field, sealed to their own key
through the signer. Each change writes a list dated after the newest one, keeping what it holds beside the kit's
listings, and a list that doesn't open is never replaced, nor one whose private items another client sealed with
NIP-04.

### Reading, and moderation

Listings are read from the app's relay, newest first, a page at a time. A search asks the relay for the category and,
for an area, the geohash cells covering it; its words, attributes, price and distance are matched on the device. The
newest label (NIP-32) the app's moderators signed about a listing is its `ModerationDecision`: a listing they
rejected or removed is in that state, and searches leave it out.

### Offers and saved searches

The service answers `ListingsError.unsupported` for offers and saved searches, so nothing of them goes to a relay:

- **Offers** travel in the chat between buyer and seller, as the chat kits' offer part, and both phones work out an
  offer's state from the steps in their chat.
- **Saved searches** stay on the phone: the app keeps them and checks each for new listings when it refreshes in the
  background.

Alerts while the app is closed need a saved-search matcher beside the app's relay, which <doc:RelaySide> describes;
the service doesn't register searches with one.

Reports, allowances and packages are unsupported too, so their parts of the marketplace stay empty. <doc:RelaySide>
says what the app's relay and photo host do.

## Topics

### The service

- ``NostrListingService``
- ``NostrListingService/Configuration``
- <doc:RelaySide>

### Events

- ``ListingEventFormat``
- ``ListingEventCodec``
