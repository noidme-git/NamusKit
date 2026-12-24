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
as the relay publishes its limits. A `pow:` answer means making the event again with more work (NIP-13), when the
plan's ``PublishPlan/proofOfWork`` reaches the difficulty the relay publishes; without it, the answer is final.

Code that publishes and reads takes a ``RelayService``, the seam a pool fills in an app: it publishes under a plan,
subscribes, and says which relays are connected, so a reader can tell "nothing is stored" from "no relay answered".
In tests and previews an ``InMemoryRelay`` fills it, with no network and on an injected date: it keeps events as
NIP-01, NIP-09 and NIP-40 say, answers as relays do, and can refuse or hold an event, or be unreachable. The relay
vectors' `store-rules` area records what it keeps and answers, so a relay's own tests can hold that relay to the same.

A ``RelayInformationFetcher`` asks a relay about itself (NIP-11) on the app's network route, and keeps each answer, a
day by default: its ``RelayInformation``, with the ``RelayLimits`` it publishes, each one it leaves out at a
conservative fallback, and how far its clock is from the device's, so events can be dated as the relay will judge them.
A ``NostrAddressResolver`` looks up a ``NostrAddress`` such as `harbour@example.com` (NIP-05), on the app's route too:
the key its domain lists for the name, and the relays for that key. It looks up only what the app asks, and whether an
app shows or checks these addresses at all is the app's own choice. Both log a relay or a domain only redacted, and
never a name looked up.

A ``NostrSigner`` signs for a person, and seals and opens text with their key: a ``LocalSigner`` for a ``PrivateKey``
the app keeps, or a signer that keeps the key elsewhere, such as a signer app that asks the person first and fails
with a ``SignerError`` when they say no. Code that signs or seals for a person takes a signer, never the key. A
``ConversationKey`` seals and opens text between two keys with NIP-44 version 2, and ``GiftWrapping`` hides who sends
what to whom, and when (NIP-59), as private messages need (NIP-17), through the sender's and the recipient's signers.

An addressable event, such as a listing its author replaces, is known by its ``Event/Address``, `<kind>:<author>:<d>`,
which an `a` tag carries; a deletion (NIP-09) names the events and addresses it takes away, and a request to vanish
(NIP-62) asks the relays it names, or every relay, to forget its author. Both are built as an ``UnsignedEvent``, which
refuses a request no relay should take, such as a deletion of a deletion, and signed like any other. A ``ListEvent``
is a list a person keeps (NIP-51), such as their bookmarks, with private items sealed to their own key through the
signer. A ``BlossomClient`` keeps blobs such as photos on Blossom servers under their SHA-256, with a kind-24242
authorization the signer signs for each upload and deletion.

Keys, IDs and signatures read and write their protocol forms: hex, and for people `npub`, `nsec` and `note`
(NIP-19). A ``PrivateKey`` never shows itself in a description or a log. A ``NostrEntity`` is a link people share to a
person, an event or an address: an `nprofile`, `nevent` or `naddr`, with relays it may be found on. ``PersonKeys`` maps
an app's people to their keys, so every kit names a key's owner the way the app does.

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

### Blobs

- ``BlossomClient``

### Encryption

- ``ConversationKey``
- ``ConversationKey/Limits``
- ``GiftWrapping``

### Protocol messages

- ``ClientMessage``
- ``RelayMessage``
