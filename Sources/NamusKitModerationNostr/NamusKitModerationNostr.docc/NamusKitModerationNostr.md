# ``NamusKitModerationNostr``

NamusKitModeration over Nostr relays: the operator's report catalogue and the report key it announces, reports and the
operator's word on them, the operator's labels on what's on screen, with the deny list its removals make, and the
person's block list in their mute list.

## Overview

An operator runs moderation for an app and signs what it publishes with keys the app pins. This kit reads what those
keys sign, as untrusted input, and gives it to the app as NamusKitModeration's values. Which keys, which relays and
which namespace are the app's configuration; the kit holds no operator of its own.

### The catalogue

A ``CatalogueSource`` reads the operator's `ReportCatalogue` from the document its keys sign (NIP-78, kind 30078,
"report-catalogue" by default), in the person's languages, checked against the reasons the app requires and the
catalogue's limits. The newest valid copy wins and is kept, so it serves when no relay answers; the app's own
catalogue serves when there's no valid copy at all, since the kit ships no reasons. The same signed document may
announce the key reports go to, in a `["report-key", hex]` tag, so the operator can rotate it:
``CatalogueSource/reportKey()`` gives the key of the copy the last load read, or nil when it announces none, and the
report service keeps the key the app pinned.

```swift
let catalogue = CatalogueSource(
    pool: pool, operators: [operatorKey], languages: Locale.preferredLanguages,
    requiring: [childSafety], fallback: appCatalogue, store: files
)
let reasons = await catalogue.load()
```

### Reports and the operator's word on them

A ``NostrReportService`` is the Moderation kit's `ReportService` over Nostr, which a `ReportDesk` files through. It
sends each report as a NIP-56 report (kind 1984): by default as a rumor sealed by the reporter, or by a one-time key for
a reason the catalogue keeps anonymous, gift-wrapped (NIP-59) to the report key and sent to the operator's relay alone;
or, when the app chooses, as an event anyone can read.

The operator's word on a ticket comes back as a private chat message (NIP-17, kind 14) from one of its keys, which any
chat client shows as a direct message. ``TicketUpdateCoding`` reads the ticket's tags in it as a
`ReportTicket.Update`. The app feeds those updates to the desk's `receive(_:)` from wherever it receives direct
messages: this kit doesn't follow the person's messages itself, nor the messages to the one-time keys of anonymous
reports, which wait for the app's chat over Nostr. <doc:ReportsOverNostr> says what each delivery shows to whom, how
anonymous reports and the report key's rotation work, and the tags of the operator's word.

```swift
let tickets = TicketUpdateCoding(operators: [operatorKey])
if let update = tickets.update(from: rumor, author: sealer) {
    await desk.receive(update)
}
```

### The operator's labels

An ``OperatorFeed`` follows the operator's labels (NIP-32, kind 1985) in one subscription: its removals, always, and
the labels on what the app shows, by address, event ID and person. It takes a label only from a pinned key, in the
operator's namespace, and only in its coarse words, "removed", "held" and "warning" by default, which never carry a
reason; anything else is ignored and counted. ``OperatorFeed/labels(for:)`` gives a subject's labels, and those on
where it sits, as `ContentLabel`s. Every removal joins ``OperatorFeed/denyList``, which hides copies the phone cached;
the list and the date the feed has read removals up to are kept in a versioned file, so a relaunch neither loses them
nor reads every removal again. Removals are read in pages, newest first, and that date moves only once every removal
since it is read. ``OperatorFeed/updates()`` tells the app when labels or the deny list change.

```swift
let feed = OperatorFeed(
    pool: pool, operators: [operatorKey], namespace: "example.moderation", keys: .npub, store: files
)
await feed.start()
await feed.follow(Set(visibleSubjects))
let hidden = await feed.denyList.denies(subject)
```

### The person's block list

A ``NostrBlockListStore`` is the Moderation kit's `BlockListStore` over the person's mute list (NIP-51, kind 10000), so
their other devices, and other Nostr apps, block what they block. People go by their keys, through the app's
`PersonKeys`, words as `word` tags, topics as `t` tags and notes as `e` tags; anything else, such as a listing, stays on
the device. Items go sealed to the person's own key by default (``NostrBlockListStore/Privacy``), and the store changes
only the items it names, so what another app keeps in the list stays. The newest version on the relays wins, and comes
to the `BlockList` with what it added and what it removed; a list whose private items the kit can't open is never
written over until the person agrees, through ``NostrBlockListStore/discardUnreadableItems()``. <doc:ReportsOverNostr>
says what the relays learn from the list.

```swift
let store = NostrBlockListStore(pool: pool, signer: signer, keys: keys, store: files)
let blocks = BlockList(store: store)
try await blocks.start()
```

### Privacy

What the operator publishes about a person's things, and the identifiers it names, are personal data: the kit's logs,
under "moderation-nostr.feed", "moderation-nostr.catalogue", "moderation-nostr.reports" and "moderation-nostr.blocks",
hold counts, the fallbacks taken, the relays' verdicts and error cases, never an identifier, a key, a report's details,
a ticket number, a blocked item, a label's words or the catalogue's. The feed, the source and the report service each
add a step to the app's data wipe, which removes what they keep: the report service's is the one-time keys of
anonymous reports. A wipe removes the block store's copies on the device and leaves the person's mute list on their
relays, which is theirs, shared with their other devices and apps.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:ReportsOverNostr>

### The catalogue

- ``CatalogueSource``

### Reports

- ``NostrReportService``
- ``NostrReportService/Delivery``
- ``TicketUpdateCoding``

### Blocks

- ``NostrBlockListStore``
- ``NostrBlockListStore/Privacy``

### Labels and the deny list

- ``OperatorFeed``
- ``OperatorFeed/Change``
- ``OperatorFeed/Vocabulary``
