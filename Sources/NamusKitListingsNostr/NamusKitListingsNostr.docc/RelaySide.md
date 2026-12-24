# The relay's side

What the app's relay and photo host do for a marketplace on Nostr, part by part, and the events from this kit each part
is tested against.

## Overview

A ``NostrListingService`` holds the phone's half of the marketplace. The other half runs on the app's servers: a relay
that takes and serves listings, a Blossom host that keeps their photos, and the parts beside them. None of it is part
of this Swift package, and nothing in the package needs it to build or test: each part is a server module of its own,
generic for any app and configured by it, for a folder of this repository outside the package's sources. None is built
yet; the rules below are the contract each meets with the adapter.

Each part is tested against events the kit's own code makes, so a module checks what phones really send rather than a
copy written by hand:

| Events | Made by |
|---|---|
| listings, valid and invalid | the service, in the app's ``ListingEventFormat``: the `listing-events` relay vectors |
| the relay's answers to a listing | the service's reading of them: the `listing-reasons` relay vectors |
| deletions | NamusKitNostr's `UnsignedEvent.deletion(of:kinds:addresses:by:reason:createdAt:)` |
| moderators' labels | the shape ``ListingEventCodec/decision(from:)`` reads |
| saved listings | NamusKitNostr's `ListEvent`, kind 10003, with private items |
| photo authorizations | NamusKitNostr's `BlossomClient`, kind 24242 |
| geohash cells | NamusKitPlaces' `Geohash.chain(lengths:)` and `Geohash.cells(covering:length:limit:)` |
| saved searches' queries | NamusKitListings' `ListingQuery.normalized(locale:)`, with no locale, as JSON |

### Write policy

The relay takes only what the marketplace is made of, and answers in the codes the adapter reads:

- **Listings** of the format's kind, signed by their owner, whose `d` keeps the address within 128 bytes, with a
  `status` of `active` or `sold`, an `expiration` (NIP-40) no further off than the marketplace's lifetime, or its
  sold lifetime when sold (`AreaListingService.Policy`), `g` cells in one chain from length 3 to 6, `https` images,
  and no more bytes than ``ListingEventFormat/maximumEventBytes``.
- **Deletions** (kind 5) by the author of what they name; **labels** (kind 1985) only from the moderators' keys; and
  each person's own **bookmark list** (kind 10003).
- **Answers.** OK for what it keeps; `duplicate:` for an event it has; `rate-limited:` when a writer goes too fast,
  which the adapter sends again later; the configuration's held answer, `restricted: held …` by default, for a listing
  it keeps for review; and `blocked:`, `invalid:` or `restricted:` for anything else it refuses. An `invalid:` answer
  whose rule names the tag it refused, such as `invalid: too dear [price-cap@price]`, is that listing field's problem
  on the phone, as ``ListingEventCodec`` lists.

### Public reads

Anyone may read listings, labels and deletions, so people browse without an account. A bookmark list is served only
to its author, after a login (NIP-42): what it holds is sealed, but its size and its changes say something about its
owner. The phone logs in with the person's key, which the app gives its relay. A read the relay closes, for want of a
login or for any other reason, is `ListingsError.networkUnavailable` on the phone, as a read no relay answers.

### Photo host

A Blossom server keeps each photo under the SHA-256 of its bytes. It answers a preflight (`HEAD /upload`, BUD-06),
takes an upload (`PUT /upload`, BUD-02), serves `GET /<sha256>`, and deletes on `DELETE /<sha256>`. Each upload and
deletion carries a kind-24242 authorization naming its verb, the hash, the host and an expiry close ahead, signed by
the uploader, and the host refuses one it has seen before. It answers 401 without a valid authorization, 404 for a
blob it doesn't have, 413 for one too large and 429 when a writer goes too fast. The adapter deletes a deleted
listing's photos itself; the host clears on its own the photos no listing has named for a while, such as a sold
listing's once its sold copy expires, or a photo whose deletion it refused.

### Search

The adapter asks the relay for the listing kind, a category's `t` tag, for a price the `l` labels of the bands it
reaches when there are few enough, and for an area the geohash cells covering it, newest first, a page at a time, as
NamusKitPlacesNostr's `NostrAreaPostService` reads an area; it matches words, attributes, price and distance on the
phone, prices in the marketplace's currency alone. A relay serves these filters as NIP-01 describes, with `created_at`
order and `limit`; a search index of its own (NIP-50) is optional and the adapter doesn't need one.

### Saved-search matcher

A person hears of new listings for a saved search while the app is closed only from a matcher beside the relay, which
pushes when one matches. The adapter doesn't register searches with one: it answers saved searches as
`ListingsError.unsupported`, so they stay on the phone, which checks them when the app refreshes. A matcher meets
this contract with the phone:

- **Registering.** The phone sends the search's query in the kit's canonical form, `ListingQuery.normalized(locale:)`
  with no locale, as JSON; its alert frequency, as they come, daily or weekly (`SavedSearch.Alerts`); a push pass
  sealed for the app's push relay, which the matcher hands on and can't open; and an expiry no more than 30 days off,
  which the matcher refuses past that. The matcher answers with a registration identifier of its own.
- **Renewing and removing.** The phone renews a registration before it expires, and removes it when the person
  deletes the search or turns its alerts off. One that isn't renewed ends at its expiry.
- **What it learns.** The query, its frequency and the sealed pass, and no more: not the search's name, which is the
  person's own words, nor who saved it.
- **Matching.** It matches each new listing the relay serves as the adapter matches on the phone: the category or one
  under it, the area, every word, the attributes and the price. It pushes no more often than the frequency allows,
  for listings newer than its last push, and never for one listing twice.

### Moderation

A listing held for review isn't served until a moderator approves it. A moderator's decision is a label (NIP-32) in the
format's ``ListingEventFormat/moderationNamespace``, naming the listing's address, signed by one of the keys in the
service's ``NostrListingService/Configuration/moderators``: the adapter reads the newest one as the listing's
`ModerationDecision`. A takedown is such a label, and the relay stops serving what it takes down.

### Console

The moderators' tool runs beside the relay: it lists held listings and reports, and signs approvals, rejections and
takedowns as labels with a moderator's key, which never leaves it. Its only contract with the adapter is the labels it
publishes.

### Deletion and retention

The relay keeps only the newest version at each address. It honours NIP-09: a deletion by `a` takes down every version
at the address dated up to the deletion, one by `e` that event, and neither is served again, nor taken again if it's
sent again. It drops what has passed its `expiration` (NIP-40). The photo host deletes a blob when its uploader asks.
Public relays the app mirrors listings to may do none of this. A sale reaches them as the listing marked sold, with an
expiry at the end of the marketplace's sold lifetime, 7 days by default (`AreaListingService.Policy`), so one that
ignores deletions shows it sold rather than for sale; a deletion reaches them only when the owner deletes the listing.
