# ``NamusKitListingsNostr``

NamusKitListings' service seam over Nostr relays, with photos on Blossom hosts: listings as addressable events their
owners sign, found by geohash, and moderated with labels.

## Overview

A ``NostrListingService`` is a `ListingService` for an app whose marketplace lives on its own Nostr relay. Each
listing is an addressable event its owner signs, NIP-99's classified listing by default, published to the app's relay
and copied to the public relays the app names. Photos go to Blossom hosts through NamusKitNostr's `BlossomClient`.

```swift
let codec = ListingEventCodec(categories: catalogue)
let service = NostrListingService(
    pool: pool,
    signer: key,
    codec: codec,
    configuration: .init(relay: appRelay, mirrorRelays: publicRelays, moderators: moderatorKeys),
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

A listing goes to the mirrors once the app's relay shows it, never while it's held. A deleted listing goes with a
NIP-09 deletion of its address and its latest version, sent to the app's relay and every mirror.

### Reading, and moderation

Listings are read from the app's relay, newest first, a page at a time. A search asks the relay for the category and,
for an area, the geohash cells covering it; its words, attributes, price and distance are matched on the device. The
newest label (NIP-32) the app's moderators signed about a listing is its `ModerationDecision`: a listing they
rejected or removed is in that state, and searches leave it out.

Offers, saved searches, saved listings, reports, allowances and packages are unsupported, so their parts of the
marketplace stay empty.

## Topics

### The service

- ``NostrListingService``
- ``NostrListingService/Configuration``

### Events

- ``ListingEventFormat``
- ``ListingEventCodec``
