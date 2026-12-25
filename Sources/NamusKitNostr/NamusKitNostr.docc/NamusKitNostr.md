# ``NamusKitNostr``

The Nostr protocol: keys and signed events, filters and subscriptions, relays and relay pools, NIP-44 encryption and
gift-wrapped private messages.

## Overview

An ``Event`` is a signed note of any kind: its ``Event/id`` is the SHA-256 of its serialization, and its
``Event/signature`` a BIP-340 Schnorr signature by its author's ``PublicKey`` (NIP-01). Every `Event` is authentic:
each way of making one, by signing an ``UnsignedEvent`` or reading JSON, checks both, so code that holds an event
never has to. An event's ``Event/expirationDate`` reads when it expires (NIP-40). ``ProofOfWork`` mines an event
before it's signed, for the work some relays ask of it, and scores the work a signed event carries (NIP-13).

A ``Relay`` is a connection to one relay, on a NamusKitRealtime `WebSocketConnection` that reconnects and moves
between networks. It publishes events and returns each answer as a ``PublishOutcome``, with the relay's
``RelayReason`` for a refusal such as `rate-limited:`. It runs subscriptions, delivering each event that matches once,
and restores them on every new socket. It logs in when the relay challenges it (NIP-42): each ``RelayCredential``'s
signer signs a login, which carries the proof tags the credential makes for that challenge, if any. Messages of a type
the kit doesn't read, such as a relay's own reports, come on ``Relay/otherFrames``. A ``RelayPool`` uses several relays
together: it publishes to the ones you choose and merges subscriptions across them.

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
"nothing is stored" from "no relay answered", and which take events now or once their socket opens, so a writer
can tell whether to send now or wait.
In tests and previews an ``InMemoryRelay`` fills it, with no network and on an injected date: it keeps events as
NIP-01, NIP-09 and NIP-40 say, answers as relays do, and can refuse or hold an event, or be unreachable. The relay
vectors' `store-rules` area records what it keeps and answers, so a relay's own tests can hold that relay to the same.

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

A subscription can read on from where it stopped, with a ``ReadCursor`` kept in the app's `KeyValueStore`
(``RelayPool/subscribe(to:on:id:resume:)``): each relay is asked only for the events since the newest it sent before the
end of its stored events, less an overlap of half an hour by default, and never from further back than a day by default.
The cursor moves on only at a relay's end of stored events, each relay at its own, and never on an end that may leave
older events unsent, as the limits the relay publishes say: no request waits for the pool to read them, and an end that
comes first waits for them instead. Every new socket, and the next launch, asks from there. An inbox of gift wraps,
dated up to two days back, reads on with that overlap, ``GiftWrapping/dateSpread``, and no longest look-back. A relay
drops an event that has expired by the time it comes (NIP-40), unless its ``Relay/Configuration/dropsExpiredEvents`` is
off, as for an archive; a fetch pages by every event the relays send and leaves such events out of its pages after, so
they never end it early. A filter's ``Filter/search`` (NIP-50) goes only to the relays that list NIP-50 in their
information, while the request's other filters go to every relay; a fetch with a search reads one page, the best matches
as the relays rank them, and its other filters only to that page, so a search is fetched apart from filters that don't
search. ``RelayPool/count(_:on:)`` asks the relays that list NIP-45 how many stored events match, each answering with a
``CountResult``, exact or estimated. The pool logs searches and counts by how many relays they reached, never the words
searched for or a relay's number.

A relay paces the events it sends, as its ``Relay/Pacing`` says: each first takes a write from a NamusKitAPI
`WriteBudget`, by default 30 at once and then 1.5 a second, half of what a common relay allows one network address, as
the devices behind one address spend the same allowance. A plan's ``PublishPlan/priority`` says how urgent an event is,
and the most urgent go first: `.high` for what a person just did, `.normal`, and `.low` for bulk work and events the
app publishes again, which leave the last writes for the more urgent, so background work never holds up what a person
types. Logins, subscriptions and their ends aren't paced, and an event the relay sends again itself, on a new socket or
after a login, takes no second write. A pool paces each relay no faster than the write buckets it publishes, for its
network and for one key, when they're stricter, from the moment it reads them, the writes already spent counted; and a
`rate-limited:` answer holds every write for the wait the relay asks, or a second when it asks for none. A relay isn't
trusted: a hold lasts at most ``Relay/Pacing/maximumRetryAfter``, one write refills in no longer, and a publish waits at
most ``Relay/Pacing/maximumWait`` for its write, or ends timed out, unsent. The relay logs only the numbers it paces by
and how long it holds its writes.

A pool keeps each relay's health, its ``RelayPool/health``, from every answer to a write and every attempt to connect,
on the pool's own clock and in memory only, so a relaunch starts every relay healthy. A relay that fails 3 times in a
row, with connections that don't open, writes with no answer or `error:` answers, rests a minute; once that rest ends,
its next failure rests it again for twice as long, up to an hour. A server that answers, but not as a relay, rests 6
hours at once. A refusal pauses only writes, while reads go on: a minute after `rate-limited:`, and 15 minutes after
`blocked:`, `restricted:` and a final `pow:`, each pause after it twice as long, up to 6 hours. A success ends a relay's
rest and starts its rests over, and a write accepted outside a pause starts its pauses over. While a relay rests, the
writes a plan doesn't need leave it out, and reads don't wait for its stored events, as long as another relay can take
them, except a subscription with no time limit, which waits for every relay; while its writes are paused, the pool sends
it no event. A relay left out of a write so is in its result's ``PublishResult/deferred``, with why and the wait until
it takes writes again, and the verdict counts it as a retry with no wait, which the relay didn't ask for. Whether a
retry is because the relays take no more for now is the result's ``PublishResult/rateLimit``, the one reading of it for
every caller: set when no relay the verdict counts failed, didn't answer or answered `error:`, and at least one answered
`rate-limited:` or has its writes paused, a paused relay counted at the time left on its pause; a relay that took the
event, refused it, held it or rests counts for neither. The
``RelayHealthPolicy`` the pool is given sets these counts and times, and the exempt relays, such as the app's own and
those a person added by hand, which never rest and never have their writes paused: only their write budget slows them.
``RelayHealth/ranked(_:)`` orders relays to try: the healthy first, then those that succeeded last, then the faster to
connect. The health logs under "nostr.health" only each rest and pause with its length, the failures or code behind it,
each relay that answers again, and how many relays are exempt, with URLs redacted, where the pool logs. The standard
policy exempts no relay, so give the pool one with the app's own relays exempt.

An app that sends through NamusKitSync's `Outbox` gives it a ``RelayPoolTransport`` over its relays. The outbox keeps
what to say, an unsigned event or a rumor and its recipient, and the transport makes and signs each item's event only
when it sends it. It keeps that event in a file store until the relays have it, so a retry after a lost answer, or
after a relaunch, sends the same event ID; it makes the event again in the same send when the relays find it too old
for their dates or short of proof of work, and tells the outbox what their answers mean. When a destination's keys
change, the app removes the events kept for its items with ``RelayPoolTransport/removeKeptEvents(for:)`` before it
asks the outbox to send them again, so each goes sealed to the new keys. An item made with
`Outbox.Item(id:destination:event:priority:)` says an unsigned event, which `makeEvent` reads back with
``UnsignedEvent/init(parsing:)``. When that event has an address, the item is a version of it: an edit made while the
version it edits still waits, as when the device is offline, goes in that version's place. The transport takes an item
while a relay its plan needs takes events: connected, or connecting and so taking them once its socket opens, and
neither resting nor with its writes paused.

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
their own key through the signer. A ``BlossomClient`` keeps blobs such as photos on Blossom servers under their SHA-256:
it asks whether a server keeps one, uploads, copies to another server, fetches and deletes, with a kind-24242
authorization the signer signs for each upload, copy and deletion. The servers it may reach and the signer for each call
are the app's, and the kit names no server: one client serves the photos a person publishes, signed with their key, as
well as blobs in transit, each signed with a key made for it alone.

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

### Leaving

When a person leaves, an app takes down on the relays what they posted before it erases anything on the device, while
it still has the keys to sign the requests and the network to send them. NamusKitCore's `DataWipe` runs its steps phase
by phase: first those that withdraw from servers, then those that stop work, then those that erase data, and last
those that erase keys and settings. This kit gives two withdraw steps:

- `DataWipe.Step.nostrDeletion(of:relays:signer:journal:)` signs a deletion (NIP-09) of what the person posted, each
  post a ``DeletionTarget`` with every relay it went to, and sends each relay a deletion of what it took.
- `DataWipe.Step.requestToVanish(from:relays:signer:journal:)` signs a request to vanish (NIP-62) and sends it only to
  the relays its ``VanishScope`` names, or, for every relay, to each relay of the pool.

Registered in this order, the relays see the deletions, then the request to vanish, and the device is erased after:

```swift
registry.add(DataWipe.Step.nostrDeletion(
    of: { await posts.relaysEachWasPostedTo() }, relays: pool, signer: signer, journal: settings, log: log
))
registry.add(DataWipe.Step.requestToVanish(
    from: .relays([appRelay]), relays: pool, signer: signer, journal: settings, log: log
))
registry.add(DataWipe.Step("calls", phase: .stop, timeLimit: .seconds(2)) { await calls.endAll() })
registry.add(DataWipe.Step("messages") { try messages.removeAll() })
registry.add(DataWipe.Step("keys", phase: .finish) { try keys.removeAll() })
registry.add(DataWipe.Step("nostr.journal", phase: .finish) {
    settings.remove("nostr.deletion.requests")
    settings.remove("nostr.vanish.requests")
})
```

Each step sends through the relays it's given, which must reach every relay a post went to: a ``RelayPool`` made with
`makeRelay` reaches one it has none for, such as a relay the app has since dropped, through one made for that send. A
step succeeds once every relay it's for has taken its request. While one refuses it, can't be reached, or doesn't answer
within the step's time limit, 30 seconds by default, the step fails with
``NostrError/requestNotTaken(refusals:retries:)`` or Core's `timedOut`, and the wipe erases nothing and stays pending.
Each step keeps what it signed in its journal, from when it's signed until the relays have it, so resuming the wipe,
after a relaunch too, asks the signer only for what it didn't sign before and sends the same request, with the same ID,
to the relays that haven't taken it; a relay that finds it too old for its dates is sent it made again with the date
now. When the relays still don't take them, an app may let the person erase the device anyway, with
`run(withdrawing: .skipFailed)` and in words of its own: the wipe's report names the withdrawals it skipped, whose
requests the relays never took. Those stay in the steps' journal, under "<id>.requests", with the person's key and what
they posted, so a later phase erases it, as the example's last step does. The steps log how many requests they send and
how many relays haven't taken them, and a relay only by its host, redacted.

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
- ``UnsignedEvent/deletionTargets``
- ``UnsignedEvent/requestToVanish(from:by:reason:createdAt:)``
- ``VanishScope``
- ``CurrentEvents``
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

### Key backup

Keep a person's ``PrivateKey`` in NamusKitIdentity's `KeyRing`, in a namespace of its own: the ring never makes a new
key over one it couldn't read, and reads each save back. To carry the key to another device or another Nostr app,
``PrivateKey/ncryptsec(passphrase:strength:security:)`` backs it up with a passphrase as an `ncryptsec` (NIP-49), text
a person can keep anywhere, and ``PrivateKey/init(ncryptsec:passphrase:maximumStrength:)`` opens it. A backup is only
as safe as its passphrase: whoever holds it can guess at the passphrase, each guess taking the strength's work.
Backing up and opening run off the caller's actor and take 64 MiB at the standard strength, so they never run in a
notification service extension; opening takes on up to 2^18, 256 MiB, unless the app allows more. A backup carries a
``KeySecurity`` byte in the clear, which says only what the app knows of how the key has been handled. Whether to offer
a backup, and the words that ask for the passphrase and say what losing it means, are the app's choice: the kit has no
words of its own. The kit never logs the key, the passphrase or the backup; show the bare ``PrivateKey/nsec`` only when
the person asks for their key.

- ``PrivateKey/ncryptsec(passphrase:strength:security:)``
- ``PrivateKey/init(ncryptsec:passphrase:maximumStrength:)``
- ``KeySecurity``

### Relays

- ``Relay``
- ``Relay/Pacing``
- ``RelayPool``
- ``RelayHealth``
- ``RelayHealth/State``
- ``RelayHealthPolicy``
- ``Filter``
- ``Filter/TagName``
- ``Subscription``
- ``SubscriptionUpdate``
- ``PublishOutcome``
- ``RelayReason``
- ``PublishPlan``
- ``PublishVerdict``
- ``PublishResult``
- ``PublishResult/RateLimit``
- ``PublishResult/Deferral``
- ``RelayService``
- ``InMemoryRelay``
- ``FetchPage``
- ``FetchCursor``
- ``FilterPlan``
- ``ReadCursor``
- ``Filter/search``
- ``RelayPool/count(_:on:)``
- ``CountResult``
- ``RelayCredential``
- ``LoginTags``
- ``LoginContext``
- ``OtherFrame``

### Sending through the Outbox

- ``RelayPoolTransport``
- ``RelayPoolTransport/MakeEvent``

### Leaving

- ``DeletionTarget``

### Relay information

- ``RelayInformationFetcher``
- ``RelayInformation``
- ``RelayLimits``
- ``RelayLimits/WriteBucket``

### Names at a domain

- ``NostrAddress``
- ``NostrAddressResolver``

### Attested logins

A relay that serves only real installs of an app checks a proof in each login.
``RelayCredential/attested(signer:attestation:tagName:label:proofMade:)`` adds one, which NamusKitIdentity's
`InstallAttestation` makes with App Attest: in each login, the install key's assertion over that login's client data,
which names the relay's URL, the challenge and the login's key, and, until the relay knows the key, the key's
attestation beside it. The assertion is what ties the proof to the login: the attestation names no challenge, so it
can't stand alone, and a relay can't present a proof it was given to another. The key ID and the objects go in
unpadded base64url. A device that can't attest, or a proof that fails, logs in without one, for the relay to decide.

The tag's name and the label that starts the client data are what the app and its relay agree on, so pass the relay's.
Tell the attestation what the relay answers, from its own report, such as one on ``Relay/otherFrames``:
`serverKnowsKey(_:)` once it accepted a login's attestation, and `reset()` when it doesn't know the key. The credential
hands the app each proof as its login is made, for the key ID `serverKnowsKey(_:)` takes: keep the latest. Give the
credential only to the relay that checks it, with an attestation kept for that relay and account alone, as every login
shows the install's key ID. Requiring a proof is the relay's choice, and the kit shows the person nothing. The
package's `relay-vectors/attest-client-data.json` gives a first login's and a later login's client data, hashes and
tags, for a relay to check its own side against. A ``Relay`` never logs a login's proof, key ID, challenge or label,
and the attestation never logs a key ID or a proof.

- ``RelayCredential/attested(signer:attestation:tagName:label:proofMade:)``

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
