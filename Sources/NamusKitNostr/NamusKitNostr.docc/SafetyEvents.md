# Safety events

Report a person or what they published, label what others publish, warn of sensitive content, mute people and words,
make sending cost some work, and read the documents a service's operator signs.

## Overview

Moderation on Nostr runs on events: reports (NIP-56) from the people who use an app, labels (NIP-32) from those who
moderate it, warnings (NIP-36) from authors themselves, and mute lists (NIP-51) each person keeps for themselves. Work
done on an event (NIP-13) makes sending many of them cost something. This kit reads and writes each of them as a
value, and reads the documents an operator signs for the apps that use a service, such as the reasons a report may
give. Which keys moderate, which namespaces an app reads, how much work it does and what it shows are the app's
choices; the kit only reads and writes.

Each example signs through a ``NostrSigner``, such as a ``LocalSigner`` for a key the app keeps, so the same code
works with a signer that keeps the key elsewhere.

## Report a person or what they published

A ``ReportEvent`` says what's reported, its ``ReportEvent/Target``, and why, its ``ReportEvent/Category``: a person,
one event, whichever version of an addressable event is at an address, such as a listing, or a blob such as a photo.
Every report names the person it's about, so a moderator can act on them too.

```swift
let report = ReportEvent(target: .address(listing), category: .spam, comment: "Posted many times")
let unsigned = report.unsigned(author: signer.publicKey, createdAt: .now)

// A report anyone can read:
_ = await pool.publish(try await unsigned.signed(by: signer), plan: PublishPlan())

// Or one only the moderator can read, as a rumor inside a gift wrap:
let wrap = try await GiftWrapping().wrap(unsigned, for: moderator, sealedBy: signer, at: .now)
_ = await pool.publish(wrap, plan: PublishPlan())
```

Read a report from either form with `ReportEvent(parsing:)`. A type NIP-56 doesn't name reads as
``ReportEvent/Category/other``, and a report that names no person, in a `p` tag, is refused with
``NostrError/malformedEvent``. Tags of the reporter's own, such as labels that say more about the report, follow the
target's, and a report read back keeps them in ``ReportEvent/tags``. An `x`, `a`, `e` or `server` tag among them can be
read as the target, so name the target only through ``ReportEvent/target``.

## Label what others publish

A ``LabelEvent`` gives labels, each a value in a namespace, to events, people, addresses, relays or topics. A
namespace says whose vocabulary a label is in, so an app reads only the namespaces it's configured with, such as its
moderators':

```swift
let removed = LabelEvent(labels: [.init(namespace: namespace, value: "removed")], targets: [.address(listing)])
let signed = try await removed.unsigned(author: moderatorSigner.publicKey, createdAt: .now).signed(by: moderatorSigner)
_ = await pool.publish(signed, plan: PublishPlan())

let filter = Filter(authors: moderators, kinds: [.label], tags: ["a": [listing.tagValue]])
for await update in try await pool.subscribe(to: [filter]) {
    guard case .event(let event, _) = update, let labels = try? LabelEvent(parsing: event) else { continue }
    apply(labels.labels.filter { $0.namespace == namespace }.map(\.value), to: labels.targets)
}
```

Labels are read as NIP-32 says. With no namespace declared in an `L` tag, a label keeps the namespace its `l` tag
marks, and one with no mark is in "ugc", content its users wrote. Once an event declares namespaces, a label in any
other is dropped. An `r` tag labels a relay only when it holds a relay's `ws` or `wss` URL; any other stays among the
event's ``LabelEvent/tags``. A label event that labels nothing is refused.

Anyone can publish labels about anything, so take them only from keys the app trusts. And anyone can read them, so
keep them to the coarse words a moderator would show everyone, such as removed, held or warning, and send the reasons
privately.

## Label your own event

An event can carry labels about itself, such as a listing's labels about its own price, and a warning that its
content may be sensitive, which a client hides until the person chooses to see it:

```swift
let note = try await UnsignedEvent(
    author: signer.publicKey,
    kind: .textNote,
    tags: [
        .labelNamespace("example.content"),
        .label(.init(namespace: "example.content", value: "bright")),
        .contentWarning("Flashing lights")
    ],
    content: text,
    createdAt: .now
).signed(by: signer)

// An event someone else published:
if let warning = event.contentWarning {
    hideUntilChosen(event, saying: warning.reason)
}
```

``Event/selfLabels`` reads an event's labels about itself by the rules above, and ``Event/contentWarning`` its first
warning, a ``ContentWarningTag`` with the author's reason, if they gave one.

## Mute people and words

A person's mute list is a ``ListEvent`` of kind ``Event/Kind/muteList``: the people, words, topics and threads they
don't want to see. Anyone may read the items in its tags. Its private items are sealed with NIP-44 to the person's own
key, through their signer, so only they can open them; put people there, unless the person means everyone to see whom
they mute:

```swift
var muted = ListEvent(kind: .muteList, publicItems: [.word("spoiler")], privateItems: [.person(stranger)])
let list = try await muted.unsigned(sealedBy: signer, createdAt: .now).signed(by: signer)
_ = await pool.publish(list, plan: PublishPlan())

// On another of the person's devices:
let filter = Filter(authors: [signer.publicKey], kinds: [.muteList])
var newest = Date.distantPast
for await update in try await pool.subscribe(to: [filter]) {
    guard case .event(let event, _) = update, event.createdAt > newest else { continue }
    muted = try await ListEvent(opening: event, with: signer)
    newest = event.createdAt
}
```

Relays keep each person's newest list of each kind, so a list written again replaces the last: give it a later date,
and keep the newest that comes, as several relays may answer with copies of different ages.
A list is opened only as its owner's: another key's is refused, and so is one whose sealed part was changed. Each tag
reads as the ``ListEvent/Item`` it names, and any other tag is kept as ``ListEvent/Item/other(_:)``, so a list
another client wrote loses nothing when it's written again. That includes a `p` or `e` tag with a relay hint or a
name after its key or ID, which still names its person or event: ``ListEvent/Item/person`` and
``ListEvent/Item/eventID`` read whom and what any item names, so reading people through `person` finds one another
client muted that way. Private items fit within what the signer seals, 65,535 bytes by default: close to 900 people.

Another client may have sealed its private items with the older NIP-04, which this kit doesn't open. They're kept as
``ListEvent/unreadablePrivateContent``, and writing the list throws ``SignerError/malformed(_:)`` with
``NostrError/unreadableListContent`` until the caller passes `discardingUnreadable: true`, once the person knows those
items go. They're never lost unnoticed.

When the person's signer can't open their list now, such as one out of reach or one that says no,
``ListEvent/init(unopened:)`` still reads what anyone may: its identifier and its public items, so the people and words
they mute in public stay muted. Its sealed part is kept unopened in the same way, so the list isn't written again until
it opens or the caller discards those items. The same reading gives another person's list, as far as anyone may read
it.

The same codec keeps a person's other lists, such as their ``Event/Kind/bookmarks``, and their sets, of kinds 30000
to 39999, each told apart from their others of its kind by its ``ListEvent/identifier``.

## Make sending cost some work

Some relays take an event only when work was done on it, which costs a person who sends one event little and anyone
who sends thousands a lot. ``ProofOfWork`` does the work before an event is signed: it adds a nonce tag and tries one
nonce after another until the event's ID begins with as many zero bits as the target. Its ID covers its author and
every field, so mine an event as it will be signed, by the signer that signs it:

```swift
let work = ProofOfWork()   // 8 bits, given up to 2 seconds
_ = await pool.publish(try await work.mine(unsigned).signed(by: signer), plan: PublishPlan())

// A gift wrap is mined on the outside, the one event relays see:
let wrap = try await GiftWrapping().wrap(unsigned, for: moderator, sealedBy: signer, at: .now, mining: work)
_ = await pool.publish(wrap, plan: PublishPlan())
```

Mining always returns, so sending never waits long. When ``ProofOfWork/timeLimit`` runs out, it halves the target and
tries again for ``ProofOfWork/fallbackTimeLimit``, down to no work at all, and the nonce tag commits only the target
the ID met. A task cancelled while it mines gets the event back without the work. A gift wrap is mined under its
one-time key, which then signs it: the rumor and the seal are as they'd be without the work, and the sender's signer
isn't asked again while the wrap is mined.

A relay, or an app, reads an event's work with ``ProofOfWork/credit(of:)``: the target its nonce tag commits or the
zero bits its ID begins with, whichever is lower, so neither a claim above the work nor a lucky ID earns more.

## Read an operator's documents

The operator of a service signs documents for the apps that use it, such as a catalogue of report reasons, and
publishes them as an app's data (NIP-78) under an identifier. An ``OperatorDocumentSource`` reads one, only from the
keys the app pins, and gives the document of the newest copy its decoder takes:

```swift
let catalogue = OperatorDocumentSource(
    identifier: "report-catalogue", operators: [operatorKey], pool: pool,
    store: files, path: "operator-documents/report-catalogue.json"
) { event in
    try ReportCatalogue(document: Data(event.content.utf8), languages: languages, requiring: required)
}
let reasons = await catalogue.load() ?? fallback // the app's own catalogue, when no copy is valid
```

It keeps the newest valid copy, signed as it came, so the document serves when no relay answers within the time
limit, and a newer copy the decoder refuses never replaces it. Its
``OperatorDocumentSource/register(into:)`` adds a step to the app's data wipe that removes the kept copy. It logs
under "nostr.operator-documents" how many copies came and were valid, the age of the copy it uses and the fallbacks it
takes, never a document, a key or the identifier.

## The same reading on a relay

A relay that reads these events, to queue reports for its moderators, to hide what they removed, or to take only
events with the work it asks for, must read them as the apps do. The package's `relay-vectors` folder holds what this
kit makes of each case, in the `reports`, `labels`, `lists` and `proof-of-work` areas: signed events, and the report,
labels, self-labels, warning or list items the kit reads from each, or why it refuses one; and each ID's zero bits and
each event's credit. A relay's tests run every case through its own code.
