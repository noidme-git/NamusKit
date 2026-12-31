# Data formats

The files a ``ListingCenter`` keeps on the device, and the bytes a conversation carries to point at a listing, so
another implementation can read them.

## Overview

The centre keeps everything under one directory of the `FileStore` the app gives it, "listings" unless the app names
another. What it keeps is the person's data: drafts and their photos, their own listings with their localities, offers,
saved searches that may hold a coordinate, what each saved search alerted, and saved listings. Give it a store whose
files are protected at least until the device's first unlock and kept out of backups. A data wipe (``ListingCenter/register(into:)``, ``ListingCenter/removeAll()``) removes the whole directory. A
payment proof is never kept.

### The envelope

Every file starts with its format version as an unsigned LEB128 varint, 2 today, then holds its content to the end:
JSON for every file but a photo's, and TLV records for a photo's bytes.

- A file in a version newer than the kit reads is left as it is and skipped, with a notice in the log. The centre
  doesn't write over a cache file it left so; a draft or a change it left so makes it keep every photo's file, since
  it can't tell which that one shows.
- A file in version 1 is read as version 2 reads it, with a listing's `moderation` in its first form, below, and is
  written in version 2 the next time it's written.
- A change version 1 queued to report a listing, in `writes/` or the outbox, is removed as the centre starts, with a
  notice, and never sent: a listing is reported through a report desk now, as its ``Listing/reportSubject``.
- A cache, draft or change file in version 1 or 2 that can't be read otherwise, or in a version the kit never wrote,
  is removed as the centre starts, with a warning.

The JSON is Foundation's `JSONEncoder` with its default settings: keys are the properties' names, an identifier is
its text, an amount a number, and a date a number of seconds since 1 January 2001 at 00:00 UTC. An optional value
that's absent is left out.

A listing's `moderation`, a ``ListingModeration``, is an object with up to three keys: `decision`, NamusKitModeration's
`ModerationDecision` (its `outcome`, `reasons`, `decisionDate`, `isAutomated`, and when present its `appeal`, with its
`deadlineDate`, `state` and `outsideRoute`, and its `caseNumber`); `fields`, the fields at fault; and
`previousCategoryID`, the category an amendment moved the listing from, absent unless one did. Version 1 wrote it
without `decision`, the decision's own keys beside `fields` and `previousCategoryID`, with `recategorized` where
version 2 writes `amended` and an appeal's `endDate` where it writes `deadlineDate`; version 2 reads that form too.
A listing read with a warning before it (``ListingVisibility``) keeps it under `warning`, NamusKitModeration's
`ContentWarning`: its `source`, `author` or `operator`, and its `reason`, absent when it gives none.

### Files

| Path | Holds | Written |
|---|---|---|
| `cache/categories` | the categories, each with its schema | when refreshed |
| `cache/packages` | the packages the marketplace sells | when refreshed |
| `cache/own-listings` | the person's own listings, newest first | when refreshed, when one is read, when the backend answers a change to one, and when time moves one |
| `cache/offers` | the person's offers, the last changed first | when refreshed, when an offer changes, and when one expires |
| `cache/saved-searches` | the person's saved searches | when refreshed, and when the backend answers a change to one, or the device keeps the change alone |
| `cache/allowances` | the person's allowances | when refreshed, read again once the backend applies a new or renewed listing while listings are metered, when a package is redeemed, and when one ends |
| `cache/saved-listings` | the saved listings, below | when refreshed, when the backend answers a save or an unsave, or the device keeps it alone, and when a saved listing is found gone |
| `cache/viewed` | other people's listings the person looked at lately, the latest first | when one is read, and when time moves one |
| `cache/saved-search-alerts` | what each saved search alerted, below | when a check alerts, or lets go of listings now seen, and when it finds a saved search gone |
| `drafts/<identifier>` | a ``ListingDraft`` | each time the draft changes, and when one of its photos is uploaded; removed once it's discarded, or the backend applies its submit |
| `writes/<identifier>` | a ``ListingWrite``: its request, state and creation date | when it's queued, when it fails, and when a photo it sends is uploaded; removed once the backend applies it, or it's taken back or replaced |
| `photos/<identifier>` | a photo's bytes, below | when it's added to a draft; removed once no draft and no change on its way shows it, and no upload on its way reads it |
| `outbox/…` | the files of NamusKitSync's `Outbox`, which sends the changes | by the outbox |

A record's file is named by its identifier's UTF-8 bytes in lowercase hex, so any identifier makes a name a store
takes.

Each cache file is a JSON object with two keys: `value`, the part, and `refreshDate`, when the backend last gave it,
which is absent for a part that has never been refreshed, as `cache/viewed` never is. The `value` of
`cache/saved-listings` is an object with two keys:

- `listings`: the ``SavedListing``s the backend confirmed, or the device keeps alone when the backend keeps none, the
  latest saved first. A save or an unsave on its way is in its change's file, not here: the snapshot shows the two
  together.
- `missingIDs`: the saved listings the backend said it no longer has when they were last read, which show as
  unavailable until they're unsaved.

A saved search the device keeps alone, because the backend keeps none, is in `cache/saved-searches` like any other.
A change on its way is in `writes/` from when it's queued, and the next start hands each one still on its way to the
outbox again, under its key, except one that waits for photos to upload, which waits again.

The `value` of `cache/saved-search-alerts` is an object with a key for each saved search that has alerted, its
identifier's text, whose value is an object with up to three keys:

- `lastAlertDate`: when the search last alerted, which ``SavedSearchSchedule`` counts the next alert from; absent
  when it never has.
- `alertedListings`: an object with a key for each listing the search alerted, its identifier's text, whose value is
  the date the listing counts as posted: when it first went live, or when it last changed for a backend that doesn't
  say. A listing in it never alerts again; one that counts as posted when the person saved the search, or last looked
  at its results, or before, is let go of, since it's no longer new. It holds at most 500 listings.
- `seenUntil`: the latest date among the listings let go of to keep within 500, so that one posted then or before
  counts as seen; absent when none was.

A photo's file holds TLV records, each a tag and its value's length as unsigned LEB128 varints, then the value: 1 the
media type, such as `image/jpeg`, as UTF-8, and 2 the encoded image. Neither may appear twice.

The outbox carries each change's request in the same envelope, version 2 around the JSON of its
``ListingWrite/Request``, under the change's identifier.

### A photo's upload

A photo added to a draft goes through these states, which the files record, so a relaunch goes on from where it was:

1. **Added.** Its bytes are in `photos/`, the draft shows it with no `url`, and its upload is in `writes/`: a
   ``ListingWrite/Request/uploadPhoto(_:)`` change, about ``ListingWrite/Target/photo(_:)``, sent through the outbox
   under its own key.
2. **Uploaded.** The backend keeps it: the draft shows it with the `url`, and the `thumbnailURL` when the backend
   keeps a smaller copy, of the copy the backend gave back, and so does a submit waiting for it in `writes/`, and its
   upload's file is gone. A submit whose photos all have a `url` is handed to the outbox; until then it waits in
   `writes/` alone, and the next start leaves it waiting.
3. **Refused.** Its upload's file holds the failure, and a submit that waited for it fails with it. Submitting again
   queues its upload again.
4. **Removed.** Once no draft and no change on its way shows it, an upload the backend can't have yet is taken back,
   and the copy of one it has is deleted: a ``ListingWrite/Request/deletePhoto(_:)`` change, holding the copy's
   `url` and `thumbnailURL` and no caption, waits in `writes/` until the backend answers, and a backend that no
   longer keeps the copy, or deletes none, counts as done. Its bytes go once no upload on its way reads them.

### A listing in a conversation

A ``Listing/Reference`` travels in a message as a typed part, whose version is the payload's own:
``Listing/Reference/payloadVersion``, 1 today, with no envelope inside. Its payload holds TLV records, each a tag and
its value's length as unsigned LEB128 varints, then the value, at most 1,024 bytes in all:

| Tag | Field | Value |
|---|---|---|
| 1 | identifier | UTF-8, 1 to 128 bytes |
| 2 | title | UTF-8, cut to 256 bytes on a character's edge when written |
| 3 | amount | plain digits 0 to 9 with at most one point between two of them, at most 64 bytes |
| 4 | upper amount | as the amount, for a price range |
| 5 | currency | three letters A to Z, as ISO 4217 |
| 6 | period | `hour`, `day`, `week`, `month` or `year` |
| 7 | cover | an https address with a host, at most 512 bytes; a writer leaves out any other |
| 8 | negotiable | the varint 1 when the price is negotiable; absent otherwise |

A price is the amount and its currency, with the other price fields beside them. A reader skips a tag it doesn't
know, so a later version can add fields, and refuses as malformed a payload over 1,024 bytes, a field written twice
or over its limit, a field that isn't what it holds, no identifier, or price fields with no amount. A version other
than 1 is unsupported.
