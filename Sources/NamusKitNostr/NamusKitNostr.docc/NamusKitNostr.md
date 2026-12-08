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

A ``ConversationKey`` seals and opens text between two keys with NIP-44 version 2, and ``GiftWrapping`` hides who
sends what to whom, and when (NIP-59), as private messages need (NIP-17).

Keys, IDs and signatures read and write their protocol forms: hex, and for people `npub`, `nsec` and `note`
(NIP-19). A ``PrivateKey`` never shows itself in a description or a log.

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
- ``SchnorrSignature``

### Relays

- ``Relay``
- ``RelayPool``
- ``Filter``
- ``Subscription``
- ``SubscriptionUpdate``
- ``PublishOutcome``
- ``RelayReason``

### Encryption

- ``ConversationKey``
- ``GiftWrapping``

### Protocol messages

- ``ClientMessage``
- ``RelayMessage``
