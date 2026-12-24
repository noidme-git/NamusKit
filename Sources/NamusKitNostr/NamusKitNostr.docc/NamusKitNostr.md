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
and restores them on every new socket. It presents credentials when the relay asks (NIP-42). A ``RelayPool`` uses several
relays together: it publishes to the ones you choose and merges subscriptions across them.

A ``NostrSigner`` signs for a person, and seals and opens text with their key: a ``LocalSigner`` for a ``PrivateKey``
the app keeps, or a signer that keeps the key elsewhere, such as a signer app that asks the person first and fails
with a ``SignerError`` when they say no. Code that signs or seals for a person takes a signer, never the key. A
``ConversationKey`` seals and opens text between two keys with NIP-44 version 2, and ``GiftWrapping`` hides who sends
what to whom, and when (NIP-59), as private messages need (NIP-17), through the sender's and the recipient's signers.

An addressable event, such as a listing its author replaces, is known by its ``Event/Address``, `<kind>:<author>:<d>`,
which an `a` tag carries; a deletion (NIP-09) names the events and addresses it takes away. A ``ListEvent`` is a
list a person keeps (NIP-51), such as their bookmarks or the people and words they mute, with private items sealed to
their own key through the signer. A ``BlossomClient`` keeps blobs such as photos on Blossom servers under their
SHA-256, with a kind-24242 authorization the signer signs for each upload and deletion.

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
- ``Event/Address``
- ``Event/expirationDate``
- ``Event/isExpired(at:)``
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
