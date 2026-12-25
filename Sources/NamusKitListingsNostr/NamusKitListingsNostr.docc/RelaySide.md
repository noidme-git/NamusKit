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
| the operator's labels | NamusKitModerationNostr's `OperatorFeed` reads them: the coarse words in the operator's namespace, as ``ListingModerationLabels`` maps them |
| saved listings | NamusKitNostr's `ListEvent`, kind 10003, with private items |
| photo authorizations | NamusKitNostr's `BlossomClient`, kind 24242 |
| geohash cells | NamusKitPlaces' `Geohash.chain(lengths:)` and `Geohash.cells(covering:length:limit:)` |
| saved searches' watches | NamusKitPlacesNostr's `AreaWatchRegistrar`, as ``SavedSearchRelayAlerts`` fills them in: the `area-watch` relay vectors |

### Write policy

The relay takes only what the marketplace is made of, and answers in the codes the adapter reads:

- **Listings** of the format's kind, signed by their owner, whose `d` keeps the address within 128 bytes, with a
  `status` of `active` or `sold`, an `expiration` (NIP-40) no further off than the marketplace's lifetime, or its
  sold lifetime when sold (`AreaListingService.Policy`), `g` cells in one chain from length 3 to 6, `https` images,
  and no more bytes than ``ListingEventFormat/maximumEventBytes``.
- **Deletions** (kind 5) by the author of what they name; **labels** (kind 1985) only from the operator's keys; and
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

A person hears of new listings for a saved search while the app is closed from a matcher beside the relay, which
pushes to the phone when a listing is what one of its watches asks for. The service keeps saved searches on the phone,
and a ``SavedSearchRelayAlerts`` keeps one watch with the matcher for each search whose alerts are on, through
NamusKitPlacesNostr's `AreaWatchRegistrar`. The `area-watch` relay vectors and their contract give the watch's
requests, the matcher's answers and what a watch matches, for any feed of area posts; for a marketplace, the matcher
meets that contract with the phone:

- **Registering.** A watch is put at its search's identifier under the matcher's endpoint, with a NIP-98 credential
  signed by a key of the watches' own. It holds only what a filter needs: the geohash cells covering the search's
  area, from length 3 to 6; its category's topic and the labels of the price bands it reaches, as NamusKitListings'
  `ListingIndexing` gives them, under the format's ``ListingEventFormat/labelNamespace``, when it has them; the
  format's ``ListingEventFormat/kind``; the least time between two alerts, from its alert frequency; a push pass
  sealed for the app's push relay, which the matcher hands on unread; and the watch's end, at most 30 days on. The
  search's words, attributes and price ranges never leave the phone. Putting a watch again replaces it.
- **Renewing and removing.** The phone puts each watch again before it ends, once a quarter of its lifetime is left by
  default, and when its search changes. It removes the watch when the person deletes the search or turns its alerts
  off, and every watch when the app's data is wiped. A watch that isn't renewed ends.
- **Answers.** As NamusKitPlacesNostr's `AreaWatchRegistrar` reads them: the phone waits as long as a `429` asks before
  it tries again, and tries again after a backoff when a request fails otherwise; a removal the matcher answers `404`
  is done.
- **Matching.** A listing matches a watch when it's filed in one of its cells, is of one of its kinds, and has one of
  its topics and one of its labels under its namespace, each unless the watch has none. The matcher pushes no more
  often than the watch's quiet period allows, and its push says how many listings matched and no more: the phone
  checks the whole search on the device and words the notification itself.
- **What it learns.** For each device, the areas, categories and price bands its person searches, how often each
  search may alert, and when each watch is put and removed; not a search's name, words or exact prices. The watches'
  own key keeps them apart from the person's posts by key only: the matcher still sees the device's network address
  on each request, as the relay beside it does on each post, unless the app sends the requests through a private
  network route, and the push relay, which opens the pass, knows the device it reaches.

### Moderation

A listing held for review isn't served until the operator approves it. The operator's word on a listing is a label
(NIP-32) in the operator's namespace, as its configuration names it, naming the listing's address, signed by one of
the keys the app pinned in NamusKitModerationNostr's `OperatorFeed`, in the coarse words alone: "removed", "held" or
"warning", never a reason. The feed follows the labels on what the app shows, and every removal into its deny list,
and the adapter reads a listing's as its `ListingModeration`, through ``ListingModerationLabels``: a removal takes the
listing down, and held and a warning restrict it. A takedown is such a label, and the relay stops serving what it takes
down. No reason travels in a public label, and the adapter reads none from one.

### Reports

A report on a listing is NamusKitModeration's report on an item, named by the listing's address and its owner's key:
the app files it through its `ReportDesk`, and NamusKitModerationNostr's `NostrReportService` sends it as its delivery
says: privately, gift-wrapped to the operator's report key and sent to the operator's relay alone, which must take it,
or publicly, as a NIP-56 report. The listing service sends none.

### Console

The operator's tool runs beside the relay: it lists held listings and reports, and signs its decisions as coarse
labels with the operator's key, which never leaves it. Its only contract with the adapter is the labels it
publishes.

### Deletion and retention

The relay keeps only the newest version at each address. It honours NIP-09: a deletion by `a` takes down every version
at the address dated up to the deletion, one by `e` that event, and neither is served again, nor taken again if it's
sent again. It drops what has passed its `expiration` (NIP-40). The photo host deletes a blob when its uploader asks.
Public relays the app mirrors listings to may do none of this. A sale reaches them as the listing marked sold, with an
expiry at the end of the marketplace's sold lifetime, 7 days by default (`AreaListingService.Policy`), so one that
ignores deletions shows it sold rather than for sale; a deletion reaches them only when the owner deletes the listing.
