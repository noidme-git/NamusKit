# ``NamusKitPlacesNostr``

NamusKitPlaces' area posts over Nostr: a post as an event its author signs, filed under its scope's geohash cells,
with its topics, labels and expiry as tags, read back checked.

## Overview

NamusKitPlaces says what an area post is, whatever backend carries it: an `AreaPost` with a feed's own `Body`, filed
under an `AreaScope`, and read through an `AreaPostService`. This kit carries them on Nostr relays, for any feed tied
to a place: notices for a neighbourhood, things lost and found, listings, or a channel for the cells around a person.

A feed writes only its own body, through an ``AreaEventCodec``: the event's content and the tags that are the body's.
An ``AreaEventMapping`` writes the rest of the event, the same for every feed, and checks it when it reads one back.
A ``NostrAreaPostService`` is the feed's `AreaPostService` over relays: it publishes, reads and withdraws posts, and
copies them to mirrors, as <doc:AreaPostsOverNostr> describes. An ``AreaWatchRegistrar`` registers a saved search with
a matcher beside the relay, which alerts the device to new posts while the app is closed.

### Getting started

```swift
let mapping = AreaEventMapping(codec: NoticeCodec(), labelNamespace: catalogue.labelNamespace)
let event = try await mapping.event(for: draft, author: signer.publicKey, createdAt: now).signed(by: signer)
let filters = try mapping.filters(in: cover, matching: query, maximumValuesPerFilter: 50)
```

### An area's tags

A post carries one `g` tag for each cell of its scope's chain, coarsest first. Relays match a tag's value exactly, so
a reader asks with the cells of one length that cover an area, and finds every post filed at that length or finer.
Topics are `t` tags, and labels are NIP-32 `l` tags under one namespace: the one the app's catalogue names, or "ugc",
for labels people choose themselves, in an app with none. A replaceable post's key is its `d` tag, and its expiry a
NIP-40 `expiration` tag. These tags are the mapping's alone, so a codec that writes one is refused.

### Reading within a relay's limits

A relay takes only so many values in one filter, and publishes how many. The mapping has no limit of its own: it
takes the relay's, and when the cover's cells, the feed's kinds and the query's topics and labels are more, it splits
them into filters that together match the same posts, the cells nearest the cover's centre first. A relay also takes
only so many filters in one request, its `max_filters`, and the list may be longer: send it over as many requests as
that needs.

### People

A post's author, and the people a query names, are the app's `PersonID`s, mapped to the keys that sign through
NamusKitNostr's `PersonKeys`: by default the neutral mapping, where a person's ID is their key's `npub`, or the
app's own. A query that names a person the mapping knows no key for is refused, and a post by a key it knows no one
by is skipped.

### Who signs

A post's author is the key that signs it. ``AreaSigning`` gives one signer for every post, such as a seller's, so all
their posts are known as theirs, or one for each cell, which the app derives, so posts in two cells aren't linked by
their key. A codec gives a kind for each way a post is kept: ephemeral, stored, or replaceable at an address; the
mapping refuses a kind relays don't keep that way.

## Topics

### Essentials

- <doc:AreaPostsOverNostr>
- ``NostrAreaPostService``
- ``AreaWatchRegistrar``

### Events

- ``AreaEventMapping``
- ``AreaEventCodec``

### Signing

- ``AreaSigning``
