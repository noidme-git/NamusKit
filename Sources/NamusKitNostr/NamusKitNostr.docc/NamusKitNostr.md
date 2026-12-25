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
and restores them on every new socket. It logs in when the relay challenges it (NIP-42): each ``RelayCredential``'s
signer signs a login, which carries the proof tags the credential makes for that challenge, if any. Messages of a type
the kit doesn't read, such as a relay's own reports, come on ``Relay/otherFrames``. A ``RelayPool`` uses several relays
together: it publishes to the ones you choose and merges subscriptions across them.

A ``NostrSigner`` signs for a person, and seals and opens text with their key: a ``LocalSigner`` for a ``PrivateKey``
the app keeps, or a signer that keeps the key elsewhere, such as a signer app that asks the person first and fails
with a ``SignerError`` when they say no. Code that signs or seals for a person takes a signer, never the key. A
``ConversationKey`` seals and opens text between two keys with NIP-44 version 2, and ``GiftWrapping`` hides who sends
what to whom, and when (NIP-59), as private messages need (NIP-17), through the sender's and the recipient's signers.

An addressable event, such as a listing its author replaces, is known by its ``EventAddress``, `<kind>:<author>:<d>`,
which an `a` tag carries; a deletion (NIP-09) names the events and addresses it takes away. A ``ListEvent`` is a
list a person keeps (NIP-51), such as their bookmarks, with private items sealed to their own key through the
signer. A ``BlossomClient`` keeps blobs such as photos on Blossom servers under their SHA-256, with a kind-24242
authorization the signer signs for each upload and deletion.

Keys, IDs and signatures read and write their protocol forms: hex, and for people `npub`, `nsec` and `note`
(NIP-19). A ``PrivateKey`` never shows itself in a description or a log.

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
- ``EventAddress``
- ``ListEvent``
- ``SchnorrSignature``

### Signing

- ``NostrSigner``
- ``LocalSigner``
- ``SignerError``

### Key backup

Keep a person's ``PrivateKey`` in NamusKitIdentity's `KeyRing`, in a namespace of its own: the ring never makes a new
key over one it couldn't read, and reads each save back. To carry the key to another device or another Nostr app,
``PrivateKey/ncryptsec(passphrase:strength:security:)`` backs it up with a passphrase as an `ncryptsec` (NIP-49), text
a person can keep anywhere, and ``PrivateKey/init(ncryptsec:passphrase:maximumStrength:)`` opens it. A backup is only
as safe as its passphrase: whoever holds it can guess at the passphrase, each guess taking the strength's work.
Backing up and opening run off the caller's actor and take 64 MiB at the standard strength, so they never run in a
notification service extension; opening takes on up to 2^18, 256 MiB, unless the app allows more. A backup carries a ``KeySecurity`` byte in the clear, which says only what the app knows of how the key has
been handled. Whether to offer a backup, and the words that ask for the passphrase and say what losing it means, are
the app's choice: the kit has no words of its own. The kit never logs the key, the passphrase or the backup; show the
bare ``PrivateKey/nsec`` only when the person asks for their key.

- ``PrivateKey/ncryptsec(passphrase:strength:security:)``
- ``PrivateKey/init(ncryptsec:passphrase:maximumStrength:)``
- ``KeySecurity``

### Relays

- ``Relay``
- ``RelayPool``
- ``Filter``
- ``Filter/TagName``
- ``Subscription``
- ``SubscriptionUpdate``
- ``PublishOutcome``
- ``RelayReason``
- ``RelayCredential``
- ``LoginTags``
- ``LoginContext``
- ``OtherFrame``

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

### Encryption

- ``ConversationKey``
- ``ConversationKey/Limits``
- ``GiftWrapping``

### Protocol messages

- ``ClientMessage``
- ``RelayMessage``
