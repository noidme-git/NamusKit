# ``NamusKitNostr``

The Nostr protocol: keys and signed events, filters and subscriptions, relays and relay pools, NIP-44 encryption and
gift-wrapped private messages.

## Overview

An ``Event`` is a signed note of any kind: its ``Event/id`` is the SHA-256 of its serialization, and its
``Event/signature`` a BIP-340 Schnorr signature by its author's ``PublicKey`` (NIP-01). Every `Event` is authentic:
each way of making one, by signing an ``UnsignedEvent`` or reading JSON, checks both, so code that holds an event
never has to.

A ``Relay`` is a connection to one relay, on a NamusKitRealtime `WebSocketConnection` that reconnects and moves
between networks. It publishes events and returns each answer as a ``PublishOutcome``, with the relay's
``RelayReason`` for a refusal such as `rate-limited:`. It runs subscriptions, delivering each event that matches once,
and restores them on every new socket. It presents credentials when the relay asks (NIP-42). A ``RelayPool`` uses
several relays together: it publishes to the ones you choose and merges subscriptions across them.

A pool publishes under a ``PublishPlan``, which says which relays must accept an event and which answer means a relay
holds it back, and gives a ``PublishResult`` with each relay's answer and a ``PublishVerdict``: accepted, held, send
it again, make it again, or refused. What each answer means comes from one table, ``RelayReason/meaning(held:)``, which
also reads the rule a relay names in brackets and the wait it asks for (``RelayReason/ruleRef``,
``RelayReason/retryAfter``). The pool doesn't send an event a relay would refuse for its expiry, its size or its date,
as the relay publishes its limits, or as the app assumes them for a relay that publishes none
(``RelayPool/Configuration``). A `pow:` answer means making the event again with more work (NIP-13), when the plan's
``PublishPlan/proofOfWork`` reaches the difficulty the relay publishes, or to the plan's whole budget from a relay that
publishes none; without a budget, the answer is final.

Code that publishes and reads takes a ``RelayService``, the seam a pool fills in an app: it publishes under a plan,
subscribes, fetches stored events a page at a time, and says which relays are connected, so a reader can tell
"nothing is stored" from "no relay answered".
In tests and previews an ``InMemoryRelay`` fills it, with no network and on an injected date: it keeps events as
NIP-01, NIP-09 and NIP-40 say, answers as relays do, and can refuse or hold an event, or be unreachable. The relay
vectors' `store-rules` area records what it keeps and answers, so a relay's own tests can hold that relay to the same.

An app that sends through NamusKitSync's `Outbox` gives it a ``RelayPoolTransport`` over its relays. The outbox keeps
what to say, an unsigned event or a rumor and its recipient, and the transport makes and signs each item's event only
when it sends it. It keeps that event in a file store until the relays have it, so a retry after a lost answer, or
after a relaunch, sends the same event ID; it makes the event again in the same send when the relays find it too old
for their dates or short of proof of work, and tells the outbox what their answers mean. An item made with
`Outbox.Item(id:destination:event:priority:)` says an unsigned event, which `makeEvent` reads back with
``UnsignedEvent/init(parsing:)``. When that event has an address, the item is a version of it: an edit made while the
version it edits still waits, as when the device is offline, goes in that version's place. The transport takes an item
while a relay its plan needs is connected, or connecting and so taking events once its socket opens.

A fetch (``RelayService/fetch(_:on:pageSize:after:)``) reads stored events newest first, 200 a page by default.
Each page asks every relay for the events up to the second the last page stopped at, drops those of that second it
returned already, and gives a ``FetchPage`` with a ``FetchCursor`` to read on from: opaque text of at most 4 KiB, which
an app keeps to go on after a relaunch, and which a fetch of other events refuses. Each event comes once, whichever
relays hold it and however many share a second; only the rest of a second that fills a whole request is skipped. A
page holds the events of the relays that answered, leaving out, and logging, one that closed the request or went
away. A fetch whose task is cancelled throws ``NostrError/cancelled`` and gives no page, so its cursor keeps the
place. A
``FilterPlan`` splits filters to what each relay publishes it takes, values per filter, filters per request and the
most a `limit` asks, or to conservative limits for a relay that publishes none. The pool logs a fetch by its counts
only.

A ``RelayInformationFetcher`` asks a relay about itself (NIP-11) on the app's network route, and keeps each answer, a
day by default: its ``RelayInformation``, with the ``RelayLimits`` it publishes, each one it leaves out at a
conservative fallback where a guess is safe and unknown where it isn't, such as the dates it accepts, and how far its
clock is from the device's, so events can be dated as the relay will judge them.
A ``NostrAddressResolver`` looks up a ``NostrAddress`` such as `harbour@example.com` (NIP-05), on the app's route too:
the key its domain lists for the name, and the relays for that key. It looks up only what the app asks, and whether an
app shows or checks these addresses at all is the app's own choice. Both log a relay or a domain only redacted, and
never a name looked up.

A ``NostrSigner`` signs for a person, and seals and opens text with their key: a ``LocalSigner`` for a ``PrivateKey``
the app keeps, or a signer that keeps the key elsewhere, such as a signer app that asks the person first and fails
with a ``SignerError`` when they say no. Code that signs or seals for a person takes a signer, never the key. A
``ConversationKey`` seals and opens text between two keys with NIP-44 version 2, and ``GiftWrapping`` hides who sends
what to whom, and when (NIP-59), as private messages need (NIP-17), through the sender's and the recipient's signers.
An ``HTTPAuthorization`` is a key's credential for one HTTP request (NIP-98): an event of kind 27235 the signer signs
for the request's URL, method and body, sent in its `Authorization` header, so a server knows which key asks.

An addressable event, such as a listing its author replaces, is known by its ``Event/Address``, `<kind>:<author>:<d>`,
which an `a` tag carries; a deletion (NIP-09) names the events and addresses it takes away, and a request to vanish
(NIP-62) asks the relays it names, or every relay, to forget its author. Both are built as an ``UnsignedEvent``, which
refuses a request no relay should take, such as a deletion of a deletion, and signed like any other. A ``ListEvent`` is
a list a person keeps (NIP-51), such as their bookmarks or the people and words they mute, with private items sealed to
their own key through the signer.
A ``BlossomClient`` keeps blobs such as photos on Blossom servers under their SHA-256: it asks whether a server keeps
one, uploads, copies to another server, fetches and deletes, with a kind-24242 authorization the signer signs for each
upload, copy and deletion. The servers it may reach and the signer for each call are the app's, and the kit names no
server: one client serves the photos a person publishes, signed with their key, as well as blobs in transit, each
signed with a key made for it alone.

Keys, IDs and signatures read and write their protocol forms: hex, and for people `npub`, `nsec` and `note`
(NIP-19). A ``PrivateKey`` never shows itself in a description or a log. A ``NostrEntity`` is a link people share to a
person, an event or an address: an `nprofile`, `nevent` or `naddr`, with relays it may be found on. ``PersonKeys`` maps
an app's people to their keys, so every kit names a key's owner the way the app does.

A ``ReportEvent`` reports a person, or something they published, to whoever moderates it (NIP-56), and a
``LabelEvent`` labels events, people and addresses in a namespace (NIP-32), as moderators do. An event can carry
labels about itself, and a ``ContentWarningTag`` (NIP-36). ``ProofOfWork`` does the work some relays ask of an event
before they take it (NIP-13), and ``GiftWrapping`` does it on the wrap, the one event they see. An
``OperatorDocumentSource`` reads a document a service's operator signs, such as a catalogue of report reasons, from
the keys the app pins, and keeps the newest valid copy for when no relay answers. <doc:SafetyEvents> shows them
together, with mute lists.

### Checked against another implementation

Besides the specifications' test vectors, the kit is checked against nostr-tools, an independent Nostr
implementation in JavaScript, both ways: nostr-tools verifies the events, NIP-44 payloads, gift wraps, filters and
protocol messages this kit writes, including a ``Relay``'s response to a challenge (NIP-42), and this kit verifies the
same made by nostr-tools. With Node.js 20 or later installed, run it from the package's root:

```sh
Tools/nostr-conformance/run.sh
```

It's a separate step from `swift test`, which needs no Node. Tools/nostr-conformance/README.md says what each step
checks; nothing from nostr-tools ships in the kit.

## Topics

### Essentials

- <doc:GettingStarted>
- ``Event``
- ``UnsignedEvent``
- ``PrivateKey``
- ``PublicKey``
- ``NostrError``

### Events

- ``Event/ID``
- ``Event/Kind``
- ``Event/Tag``
- ``Event/expirationDate``
- ``Event/isExpired(at:)``
- ``Event/Address``
- ``UnsignedEvent/deletion(of:kinds:addresses:by:reason:createdAt:)``
- ``Event/deletionTargets``
- ``UnsignedEvent/requestToVanish(from:by:reason:createdAt:)``
- ``VanishScope``
- ``NostrEntity``
- ``PersonKeys``
- ``ListEvent``
- ``ProofOfWork``
- ``SchnorrSignature``

### Signing

- ``NostrSigner``
- ``LocalSigner``
- ``SignerError``
- ``HTTPAuthorization``

### Relays

- ``Relay``
- ``RelayPool``
- ``Filter``
- ``Filter/TagName``
- ``Subscription``
- ``SubscriptionUpdate``
- ``PublishOutcome``
- ``RelayReason``
- ``PublishPlan``
- ``PublishVerdict``
- ``PublishResult``
- ``RelayService``
- ``InMemoryRelay``
- ``FetchPage``
- ``FetchCursor``
- ``FilterPlan``

### Sending through the Outbox

- ``RelayPoolTransport``
- ``RelayPoolTransport/MakeEvent``

### Relay information

- ``RelayInformationFetcher``
- ``RelayInformation``
- ``RelayLimits``
- ``RelayLimits/WriteBucket``

### Names at a domain

- ``NostrAddress``
- ``NostrAddressResolver``

### Blobs

- ``BlossomClient``

### Safety

- <doc:SafetyEvents>
- ``ReportEvent``
- ``LabelEvent``
- ``ContentWarningTag``
- ``OperatorDocumentSource``

### Encryption

- ``ConversationKey``
- ``ConversationKey/Limits``
- ``GiftWrapping``

### Protocol messages

- ``ClientMessage``
- ``RelayMessage``
