# Report records

What a device and an operator's server must agree on about a report, to the byte: its ticket number, the moves
between its states, the digest of the report as filed, and the catalogue's document. Both sides check them against
the same vectors.

## Overview

A person files a report and follows its ticket on their device; the operator takes the report on its own server,
which may be written in another language. Four things pass between the two that each side works out for itself, so
each is fixed here, and the kit writes cases of each to the package's `relay-vectors` folder for an operator's server
to check its own code against.

All of it is pure value code: it gives the same answer on any device, reads no clock and logs nothing. The record
digest stands for the person's own words, so code that logs never writes it.

### The ticket number

A ticket's ``ReportTicket/Number``, such as R-7K2M-9QXD-4HTA, is worked out from the report's identifier, so the
device shows it the moment the report is filed, before it's sent, and the operator works out the same one from the
report it takes:

1. Take the report identifier's UTF-8 as the device made it, 1 to 128 bytes, never normalised.
2. Work out its SHA-256 and keep the first 60 bits, the most significant first.
3. Write them as 12 symbols of Crockford's base32, `0123456789ABCDEFGHJKMNPQRSTVWXYZ`, the most significant first.
4. Put "R-" before them and a hyphen after every fourth: R-XXXX-XXXX-XXXX.

A person may type a number back in any case, with hyphens anywhere after the R or none: I and L read as 1 and O as 0,
and U, which the alphabet leaves out, is no number's. ``ReportTicket/Number/init(rawValue:)`` reads it so, and a
number is always written in capitals, in its three groups.

Sixty bits make two reports with one number unlikely, not impossible. An operator that meets a number another report
already holds refuses the newer report as a copy: its ticket fails, and filing it again makes a new report, with a new
identifier and so a new number.

### The states and their moves

A ticket's ``ReportTicket/State`` moves only along this map, which the device and the operator both keep:

| From | May move to |
|---|---|
| `waiting` | `sent`, `failed` |
| `sent` | `acknowledged`, `failed` |
| `acknowledged` | `decided` |
| `decided` | `appealed`, `closed` |
| `appealed` | `decided` |
| `closed` | nothing: it's the end |
| `failed` | nothing: it's the end |

Every other move is refused, a state to itself among them, so an update that comes twice changes nothing the second
time. A report fails only while it's waiting or just sent, when the operator refuses it or takes it for a copy; once
it's acknowledged, its next move is a decision. ``ReportTicket/State/canMove(to:)`` is the map.

``ReportTicket/applying(_:)`` moves a ticket by an operator's ``ReportTicket/Update``. It gives nil for an update that
names another ticket's number or a move the map refuses. Otherwise the ticket keeps its identifier and number and takes
the update's state; an acknowledgement records its date as ``ReportTicket/acknowledgedDate``, and a due date or a
decision the update gives replaces the ticket's, while one it leaves out keeps it, so an appealed ticket keeps the
decision appealed until a new one comes.

An operator's cases may pass through states of its own, such as one for a case it holds while it looks; what it sends
a device is always one of these, along a move the map allows.

### The record digest

``Report/recordDigest`` is SHA-256 over the report's canonical record, in lowercase hex. The record is this object,
written as canonical JSON (RFC 8785): keys sorted, no space, and nothing escaped that needn't be.

```json
{"answers":{"contact":"…","isOnBehalf":true,"links":["https://…"]},"creationDate":1800000000,
 "details":"…","evidenceCount":2,"id":"…","reasonID":"…","subjectKind":"message","v":1}
```

| Field | Holds |
|---|---|
| `v` | the record's format, 1 |
| `id` | the report's identifier |
| `subjectKind` | the kind of thing reported: `person`, `item`, `message` or `media` |
| `reasonID` | the reason's identifier, from the catalogue |
| `details` | the person's own words, there even when empty |
| `answers` | its `links`, there even when there are none, with `contact` when the person gave one and `isOnBehalf` only when it's `true` |
| `creationDate` | when the report was made, in whole seconds since 1970, rounded down, from 0 to 2⁵³ − 1 |
| `evidenceCount` | how many pieces of evidence the report attaches, of every kind |

Text is its UTF-8 as the person typed it, never normalised, and a link is its absolute text. Of the evidence only the
count goes in: its bytes stay out, so proof the operator keeps apart from the report doesn't change the digest. A
report that isn't on behalf of someone else has no `isOnBehalf`, as one whose reason doesn't ask.

The subject's identifiers stay out of the record: who made it, where it sits and its own identifier are the app's
names for them, which a transport may carry under names of its own, such as a person's key, or not at all. Which
subject a report names is checked where it's carried, by the transport's own format.

An operator can work the digest out only over what reached it, so a transport that carries reports delivers each
field of the record as it is: the report's identifier, the reason's, the kind of subject, the details, the creation
date in whole seconds, the contact, whether the report is on behalf of someone else when it is, each link in order,
and every piece of evidence, of whatever kind.

The operator works out the digest over the report as it recorded it and sends it on its updates, as
``ReportTicket/Update/recordDigest``. The device keeps its own on the ticket, as ``ReportTicket/recordDigest``, and
``ReportTicket/recordMatches(_:)`` compares the two: true when they're the same, so the person can see the operator
holds what they filed, false when they differ, and nil when there's nothing to compare, as the update is another
ticket's or one of the two has no digest.

### The catalogue's document

The operator publishes its ``ReportCatalogue`` in one written format, and its own server reads the same file to check
the reports it takes: that each names a reason the catalogue has, for the kind of subject reported.

```json
{"v": 1, "version": 3, "issuedDate": 1800000000, "languages": ["en", "hi"],
 "reasons": [{"id": "scam", "title": {"en": "Scam", "hi": "…"}, "subjects": ["item", "message"],
              "clockID": "standard", "asks": ["links"]}],
 "clocks": [{"id": "standard", "acknowledgeWithin": 86400, "resolveWithin": 1296000}],
 "contact": {"title": {"en": "Complaints officer"}, "email": "…"}, "appealRoute": "https://…"}
```

``ReportCatalogue/init(document:languages:requiring:limits:)`` reads it strictly, as the untrusted input it is: one
JSON document, no key repeated in an object, and every field the format knows holding a value of its kind, never
`null`. The document needs its `v`, `version`, `issuedDate`, `languages` and `reasons`, and a reason its `id`, `title`
and `subjects`; what either leaves out holds nothing, or reads as false or empty. Dates and a clock's times are whole
seconds, at most 2⁵³ − 1, no date comes before 1970, and links are absolute. The catalogue it reads is
then checked with ``ReportCatalogue/validated(requiring:limits:)``, so a document that breaks the format, the
catalogue's rules or its limits, or lacks a reason the app requires, throws ``ModerationError/invalidCatalogue``.

An app may set limits of its own; the kit's defaults, which the vectors use, are:

| Limit | Default |
|---|---|
| reasons | at most 64 |
| clocks | at most 16 |
| a reason's, a group's or the contact's title | at most 120 characters |
| a reason's summary | at most 400 characters |
| the contact's name, email address, phone number and postal address, each | at most 254 characters |

Characters are counted as a person sees them, as Unicode's extended grapheme clusters, so a flag or a family of
joined emoji is one. A title, summary or contact field that holds nothing but Unicode's spaces and line breaks is
refused, whatever its length.

Each title, summary and group is an object of words by language. `languages` lists the languages the document gives,
each once, the first of them the one every word has; each is a tag of parts of 1 to 8 ASCII letters or digits,
joined by hyphens, such as `zh-Hans`, and a document with any other is refused. The language picked is the one the
document offers for the first of the person's it has one for:

1. Their whole tag, then the tag with its last part dropped, one part at a time, as RFC 4647 looks tags up, so
   zh-Hans-CN finds zh-Hans before zh, and a person reading Simplified Chinese never gets Traditional when both are
   offered.
2. Failing that, the tag offered that shares the most of its first parts, at least the first, the earliest offered on
   a tie: zh-Hans-CN finds zh-Hans-SG before zh-Hant-TW. A tag in another script is never picked this way: when both
   tags have a script, a second part of 4 letters such as `Hans` or `Latn`, and they differ, the tag offered is
   passed over. So a person whose languages are zh-Hans-CN then en, reading a document in en and zh-Hant, gets en,
   and sr-Latn-RS then en against en and sr-Cyrl gets en too.

Tags are compared ignoring the case of ASCII letters only, as code in any language can, and a person's underscore
reads as a hyphen. When the document offers none of the person's languages, its first is picked. A word missing in
the language picked is given in the first.

``ReportCatalogue/document(language:)`` writes a catalogue as this format, its words under one language, as canonical
JSON, so the same catalogue always gives the same bytes. Its dates are written in whole seconds, rounded down, and it
reads back as the same catalogue.

#### Versions

- `v` is the document's format. The kit reads and writes format 1 and refuses any other, a newer one among them, so a
  device that can't read a newer file keeps its last good catalogue instead of misreading it.
- Fields the format doesn't know are ignored at every level, so a field added later that an older device can pass
  over keeps the format at 1. A change an older device would misread, such as a field whose meaning changes, takes a
  new format.
- A value the format doesn't know in a list it knows is refused, not passed over: an older device refuses the whole
  document for a new kind of subject in a reason's `subjects` or a new value in its `asks`, and keeps its last good
  catalogue. So a new kind of subject or a new ask takes a new format, as a changed meaning does.
- `version` counts the operator's editions of its catalogue, within one format; `issuedDate` says when it issued this
  one.

### Checked on both sides

The kit's tests write these cases to the package's `relay-vectors` folder and check them on every run, against
samples worked out apart from the kit, such as numbers and digests made with another language's SHA-256:

- `tickets.json`, from `TicketVectorTests`: report identifiers and their numbers, in ASCII and other scripts, at 1 and
  128 bytes, and those no report may have; text as a person types it and the number it reads as; every pair of states
  and whether the move is allowed; and reports with their canonical record and its digest.
- `catalogue.json`, from `CatalogueVectorTests`: documents with the person's languages and the reasons an app requires,
  each refused, or read with the language picked and, for each kind of subject, the first reasons and the groups that
  ``ReportCatalogue/reasons(for:)`` gives.

`MANIFEST.json` gives each file's SHA-256 and its count of cases. An operator's tests read the files, check them
against the manifest, and run every case through the operator's own code; they never write them. So a change to any
of these rules is made in the kit first, then in the files, then on the operator's side.
