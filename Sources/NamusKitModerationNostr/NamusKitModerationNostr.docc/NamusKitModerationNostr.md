# ``NamusKitModerationNostr``

NamusKitModeration over Nostr relays: the operator's report catalogue.

## Overview

An operator runs moderation for an app and signs what it publishes with keys the app pins. This kit reads what those
keys sign, as untrusted input, and gives it to the app as NamusKitModeration's values. Which keys, which relays and
which namespace are the app's configuration; the kit holds no operator of its own.

### The catalogue

A ``CatalogueSource`` reads the operator's `ReportCatalogue` from the document its keys sign (NIP-78, kind 30078,
"report-catalogue" by default), in the person's languages, checked against the reasons the app requires and the
catalogue's limits. The newest valid copy wins and is kept, so it serves when no relay answers; the app's own
catalogue serves when there's no valid copy at all, since the kit ships no reasons.

```swift
let catalogue = CatalogueSource(
    pool: pool, operators: [operatorKey], languages: Locale.preferredLanguages,
    requiring: [childSafety], fallback: appCatalogue, store: files
)
let reasons = await catalogue.load()
```

### Privacy

What the operator publishes about a person's things, and the identifiers it names, are personal data: the kit's logs,
under "moderation-nostr.catalogue", hold counts, the fallbacks taken and error cases, never
an identifier, a key, a label's words or the catalogue's.

## Topics

### The catalogue

- ``CatalogueSource``
