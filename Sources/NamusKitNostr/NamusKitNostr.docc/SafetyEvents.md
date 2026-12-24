# Safety events

Report a person or what they published, label what others publish, warn of sensitive content, and read the documents
a service's operator signs.

## Overview

Moderation on Nostr runs on events: reports (NIP-56) from the people who use an app, labels (NIP-32) from those who
moderate it, and warnings (NIP-36) from authors themselves. This kit reads and writes each of them as a value, and
reads the documents an operator signs for the apps that use a service, such as the reasons a report may give. Which
keys moderate, which namespaces an app reads and what it shows are the app's choices; the kit only reads and writes.

## Report a person or what they published

A ``ReportEvent`` says what's reported, its ``ReportEvent/Target``, and why, its ``ReportEvent/Category``: a person,
one event, whichever version of an addressable event is at an address, such as a listing, or a blob such as a photo.
Every report names the person it's about, so a moderator can act on them too.

```swift
let report = ReportEvent(target: .address(listing), category: .spam, comment: "Posted many times")
let unsigned = report.unsigned(author: key.publicKey, createdAt: .now)

// A report anyone can read:
_ = await pool.publish(try unsigned.signed(with: key))

// Or one only the moderator can read, as a rumor inside a gift wrap:
_ = await pool.publish(try GiftWrapping().wrap(unsigned, for: moderator, sealedBy: key, at: .now))
```

Read a report from either form with `ReportEvent(parsing:)`. A type NIP-56 doesn't name reads as
``ReportEvent/Category/other``, and a report that names no person, in a `p` tag, is refused with
``NostrError/malformedEvent``. Tags of the reporter's own, such as labels that say more about the report, follow the
target's, and a report read back keeps them in ``ReportEvent/tags``.

## Label what others publish

A ``LabelEvent`` gives labels, each a value in a namespace, to events, people, addresses, relays or topics. A
namespace says whose vocabulary a label is in, so an app reads only the namespaces it's configured with, such as its
moderators':

```swift
let removed = LabelEvent(labels: [.init(namespace: namespace, value: "removed")], targets: [.address(listing)])
let signed = try removed.unsigned(author: moderatorKey.publicKey, createdAt: .now).signed(with: moderatorKey)
_ = await pool.publish(signed)

let filter = Filter(authors: moderators, kinds: [.label], tags: ["a": [listing.tagValue]])
for await update in try await pool.subscribe(to: [filter]) {
    guard case .event(let event, _) = update, let labels = try? LabelEvent(parsing: event) else { continue }
    apply(labels.labels.filter { $0.namespace == namespace }.map(\.value), to: labels.targets)
}
```

Labels are read as NIP-32 says. With no namespace declared in an `L` tag, a label keeps the namespace its `l` tag
marks, and one with no mark is in "ugc", content its users wrote. Once an event declares namespaces, a label in any
other is dropped. A label event that labels nothing is refused.

Anyone can publish labels about anything, so take them only from keys the app trusts. And anyone can read them, so
keep them to the coarse words a moderator would show everyone, such as removed, held or warning, and send the reasons
privately.

## Label your own event

An event can carry labels about itself, such as a listing's labels about its own price, and a warning that its
content may be sensitive, which a client hides until the person chooses to see it:

```swift
let note = try UnsignedEvent(
    author: key.publicKey,
    kind: .textNote,
    tags: [
        .labelNamespace("example.content"),
        .label(.init(namespace: "example.content", value: "bright")),
        .contentWarning("Flashing lights")
    ],
    content: text,
    createdAt: .now
).signed(with: key)

// An event someone else published:
if let warning = event.contentWarning {
    hideUntilChosen(event, saying: warning.reason)
}
```

``Event/selfLabels`` reads an event's labels about itself by the rules above, and ``Event/contentWarning`` its first
warning, a ``ContentWarningTag`` with the author's reason, if they gave one.

## Read an operator's documents

The operator of a service signs documents for the apps that use it, such as a catalogue of report reasons, and
publishes them as an app's data (NIP-78) under an identifier. An ``OperatorDocumentSource`` reads one, only from the
keys the app pins, and gives the document of the newest copy its decoder takes:

```swift
let catalogue = OperatorDocumentSource(
    identifier: "report-catalogue", operators: [operatorKey], pool: pool,
    store: files, path: "operator-documents/report-catalogue.json"
) { event in try JSONDecoder().decode(ReportCatalogue.self, from: Data(event.content.utf8)) }
let reasons = await catalogue.load() ?? .standard
```

It keeps the newest valid copy, signed as it came, so the document serves when no relay answers within the time
limit, and a newer copy the decoder refuses never replaces it. Its
``OperatorDocumentSource/register(into:)`` adds a step to the app's data wipe that removes the kept copy. It logs
under "nostr.operator-documents" how many copies came and were valid, the age of the copy it uses and the fallbacks it
takes, never a document, a key or the identifier.

## The same reading on a relay

A relay that reads reports and labels, to queue them for its moderators or to hide what they removed, must read them
as the apps do. The package's `relay-vectors` folder holds what this kit makes of each case, in the `reports` and
`labels` areas: signed events, and the report, labels, self-labels or warning the kit reads from each, or why it
refuses one. A relay's tests run every case through its own code.
