# ``NamusKitListings``

Listings for any marketplace, such as things for sale, homes to rent, jobs and services: a listing's life and its
moves, category schemas and their checks, offers between a buyer and a seller, allowances and packages, and saved
listings and searches, with no views and no words of its own, over any backend.

## Overview

The values here are a marketplace's, whatever backend holds it: a ``Listing`` with what its owner wrote, its
``ListingContent``; the ``ListingCategory`` it's in, whose ``ListingSchema`` says what its listings hold; a
``ListingOffer`` and its rounds; the ``Allowance``s and ``ListingPackage``s that meter what a person may post; and the
``SavedListing``s and ``SavedSearch``es a person keeps. The backend is the authority on each of them: the kit's rules
let an app show what's allowed, and what's wrong, before the person tries. A listing a paid placement lifts is an ad,
and ``Listing/isSponsored(at:)`` is the one rule that says so, with no switch to show it without the sponsored mark.

Every word a person sees comes from the backend, such as category, attribute and option titles and the operator's
reasons, or from the app, such as field names, state names and what each problem means. So the kit ships no strings:
NamusKitListingsUI's `ListingWords` has default words for those, which an app replaces as it likes.
Identifiers are checked where they come in, people are NamusKitCore's `PersonID`s, and code that logs writes an
identifier only redacted, never a title, an amount or a place.

### Any backend

The kit reaches the marketplace only through ``ListingService``, which names no transport, address or wire format.
The backend can be a server of the app's own or a set of Nostr relays: an adapter of the protocol holds what's
particular to it, maps its failures onto ``ListingsError`` and logs its own transport's details. Two promises hold
for every adapter:

- **A change happens once.** Every change carries a key, a ``ListingWrite/ID`` made on the device, and a change sent
  again after a lost answer changes nothing more. Offers, saved searches and photos keep the identifiers the device
  made for them.
- **A revision is the adapter's.** ``Listing/revision`` is optional. An edit sends back the one it began from, and the
  adapter says whether a late edit is refused with ``ListingsError/conflict`` or the newest edit wins.

The kit's ``InMemoryListingService`` is an adapter for tests and previews.

### The centre

An app holds the person's side of the marketplace in one ``ListingCenter``, made when they sign in. It keeps a
``ListingsSnapshot`` across launches: the catalogue, their own listings and those they looked at, drafts, offers, saved
searches and listings, and allowances, as the backend confirmed them, with the moves time makes applied on the clock
it's given. Every change is checked first, then queued in an outbox and sent once, in order, under its key, and tried
again while the backend can't be reached; ``ListingsSnapshot/writes`` say what's on its way. A draft's photos upload as
they're added, and a submit waits for those still uploading. A draft's form asks the centre for each attribute's
options, and which allowance a listing would use; a package bought is redeemed through it. Saving a listing shows at
once. A backend that keeps no saved listings or searches leaves them to the device. From the app's background refresh,
``ListingCenter/checkSavedSearches()`` finds the new listings that match each saved search whose alerts are due, as
``SavedSearchSchedule`` says, for the app to tell the person of in its own words. Its data wipe step erases everything
it keeps, and <doc:DataFormats> gives the files.

### Searching

What a search finds has one rule, ``ListingQuery/matches(_:in:currencyCode:locale:areaTolerance:)``: each word of the
query starts a word of the listing's title or details, folded so that case, accents and how a keyboard wrote a word
don't count, and where every letter of a script written without spaces between words, such as Chinese or Thai, starts
a word, as an emoji does; the listing is in the query's category or one under it; its attributes meet the
constraints; its price, or some part of its range, is within the span, in the marketplace's currency; and it's in the
area. A backend that
searches on the device, such as ``InMemoryListingService``, decides with it, as does one that checks on the device what
a coarser search found. A server that searches for itself decides for itself, and the centre shows, and alerts, what
the backend finds.

A backend that narrows a search by exact values, such as a relay's tags, indexes listings with ``ListingIndexing``. A
listing's topics are its category and every one above it, so a search in any category sends one topic. Its price
labels are the bands its price reaches: the catalogue's bands, or the standard ones when there's no catalogue. A
search by price is narrowed by the labels of the bands its span reaches, at most twelve, and the matcher then checks
each listing exactly. Both are pure value code, and log nothing.

### Listings as area posts

A marketplace needs no server of its own when its listings are posts filed in areas, such as on relays:
``AreaListingService`` is a ``ListingService`` over any area post service of NamusKitPlaces. A listing is a replaceable
post at an address its first change's key makes, filed in its place's cells, its category and those above it as topics,
and its price's bands as labels (``ListingIndexing``); the post places it only at its finest cell's centre, so the exact
place stays on the device. A search reads the area's pages until it has a page of matches,
and checks each listing on the device with the one matcher. The owner's moves withdraw a post or publish it again, and
a journal on the device keeps what the area no longer serves, or doesn't yet, so the person's own listings show them.
Photos go to the photo host it's given, any of NamusKitMedia's `PhotoHost`s, such as one over Blossom servers, where
anyone with their address can fetch them, so the service prepares each itself before it's published: upright,
downscaled, re-encoded and stripped of all metadata, location included, with a thumbnail beside it. The host gets only
what the service prepared, whatever the app passed in. A photo comes off the host once nothing shows it: when it's
deleted, when its listing drops it and the area serves no older version that shows it, and when its listing is deleted.
One the host doesn't take down waits in the journal, and goes with a later call once its wait is over, from a minute up
to a day; one the host refuses five times is given up, and stays on the host. Saved listings go through a
``SavedListingsSync``, such as a private list on relays, or stay on the device with the centre; saved searches stay on
the device too, and offers travel in the conversation about a listing. Its data wipe step removes the journal.

### Moderation and reports

A listing is NamusKitModeration's subject as its ``Listing/reportSubject``: `ReportSubject.item`, by the listing's
identifier, owned by its owner. A person reports one through the app's `ReportDesk`, for one of the reasons the desk's
`ReportCatalogue` lists for items, never through the listing service, so a report on a listing travels as a report on
anything else in the app does. The operator's word on a listing arrives as its ``ListingModeration``, in
``Listing/moderation``: NamusKitModeration's `ModerationDecision`, with the fields it points at and the category a
listing it moved was in; a listing it rejected or removed is in that state. Which listings a person sees is a
``ListingVisibility``: NamusKitModeration's `VisibilityPolicy`, from what the person blocks and what the operator
denies and labels, so a marketplace hides what every other list in the app hides, and a listing behind a warning
carries it in ``Listing/warning``.

### An adapter over Nostr

An adapter that keeps listings on Nostr relays, such as NamusKitListingsNostr's, follows these rules:

- **Listings.** A listing is an addressable event, such as a classified listing of NIP-99, and its identifier is the
  event's address, `<kind>:<owner's key>:<d>`, so only its owner can publish it. Its photos are kept on a Blossom
  server, prepared before they're uploaded. People find listings by geohash tags at several lengths, whose cells are
  NamusKitPlaces' `Geohash`.
- **Once each.** An event's identifier is its key on the relays: the adapter signs one event for each
  ``ListingWrite/ID`` and sends that same event again, and a relay's `duplicate:` answer means the change is done.
- **No compare and swap.** Of two versions of a listing, the one with the newer `created_at` wins, and the adapter
  dates each version after the one it made before, even one made in the same second, so a late edit isn't refused
  and takes effect; the adapter's revision is the event's ID. An adapter that keeps those dates in memory, as
  NamusKitListingsNostr's does, dates its first version after a relaunch, and one made on another device, by the
  clock alone, and the last version may be dated ahead of that clock, after a burst of edits or by a clock that runs
  ahead.
- **Time and endings.** A NIP-40 expiration gives ``Listing/expirationDate``. A sold or closed listing carries a
  `status` tag, and a listing its owner deletes goes with a NIP-09 deletion, sent to every relay it was posted to,
  and then its photos are deleted from the Blossom server.
- **Moderation and limits.** The relay's answers map onto the kit's: `rate-limited:` is
  ``ListingsError/rateLimited(retryAfter:)``, and `restricted:` a listing held for review or refused. The coarse word
  the operator put on a listing (NIP-32), "removed", "held" or "warning", followed through NamusKitModerationNostr's
  `OperatorFeed`, is its ``ListingModeration``, with no reason, as a public label carries none; reports go through the
  report desk. Allowances follow the relay's write policy; an adapter with none to report leaves
  ``ListingService/allowances()`` unsupported.
- **Offers and saved searches** stay off the relays, unsupported: offers travel in the chat between buyer and seller,
  and saved searches stay on the device.

## Topics

### Essentials

- ``ListingCenter``
- ``ListingsSnapshot``
- <doc:GettingStarted>
- <doc:DataFormats>

### Listings

- ``Listing``
- ``ListingContent``
- ``ListingField``
- ``AttributeValue``

### A listing's life

- ``ListingLifecycle``

### Categories and schemas

- ``ListingCategory``
- ``CategoryTree``
- ``ListingSchema``
- ``ListingAttribute``
- ``ListingProblem``

### Offers

- ``ListingOffer``
- ``ListingOffer/Negotiation``

### Allowances and packages

- ``Allowance``
- ``AllowanceLedger``
- ``ListingPackage``
- ``PackageOrder``

### Searching

- ``ListingQuery``
- ``ListingResults``
- ``ListingIndexing``

### Saved listings and searches

- ``SavedListing``
- ``SavedSearch``
- ``SavedSearchSchedule``
- ``SavedSearchAlert``

### Moderation

- ``ListingModeration``
- ``ListingVisibility``
- ``ListingReport``

### Drafts and changes

- ``ListingDraft``
- ``ListingWrite``

### Conversations

- ``Listing/Reference``

### The backend

- ``ListingService``
- ``AreaListingService``
- ``SavedListingsSync``
- ``InMemoryListingService``

### Errors

- ``ListingsError``
