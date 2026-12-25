# ``NamusKitIdentity``

Keys, signatures, sealing and identities for an app, built on CryptoKit.

## Overview

An ``Identity`` is a ``SigningKey`` and a ``PrivateAgreementKey`` kept together. Its ``PublicIdentity`` is what other
people get: a ``VerifyingKey`` that checks its signatures, a ``PublicAgreementKey`` that messages are sealed to, and a
``Fingerprint`` that tells it apart. A ``KeyRing`` keeps private keys of one type in a secret store, such as the
keychain: an app's identities in one ring, a signing key of another purpose in a ring of its own.

Each key does its own job, so the code reads the same everywhere:

- A ``SigningKey`` signs, and its ``VerifyingKey`` checks with ``VerifyingKey/isValidSignature(_:for:)``.
- An ``Identity`` seals to another identity with ``Identity/seal(_:to:authenticating:)``, signed so the recipient
  learns who sealed it, and opens what was sealed to it with ``Identity/open(_:authenticating:)``.
- A ``PublicAgreementKey`` seals anonymously with ``PublicAgreementKey/seal(_:authenticating:)`` (HPKE), and its
  ``PrivateAgreementKey`` opens with ``PrivateAgreementKey/open(_:authenticating:)``.
- Two identities agree a ``SecretKey`` for each direction with ``Identity/sharedKeys(with:info:)``. A ``SecretKey``
  seals and opens with ChaCha20-Poly1305 and derives further keys with HKDF.

Public values have a raw form (`rawRepresentation`), a text form in unpadded base64url, and a `Codable` form, so they
travel in binary frames, links, QR codes and JSON alike. Private keys never show themselves in descriptions or
mirrors.

## Topics

### Essentials

- <doc:GettingStarted>
- ``Identity``
- ``PublicIdentity``
- ``Fingerprint``

### Signing

- ``SigningKey``
- ``VerifyingKey``
- ``Signature``

### Sealing and key agreement

- ``PrivateAgreementKey``
- ``PublicAgreementKey``
- ``SecretKey``

### Passphrase sealing

``PassphraseSealing`` seals any secret with a passphrase, for a backup a person can carry to another device and open
there: scrypt derives a key from the passphrase at a ``PassphraseStrength``, and XChaCha20-Poly1305 seals the secret
under it into a ``SealedSecret``, whose parts the app keeps in a format of its own. The standard strength takes 64 MiB,
more than a notification service extension may use, so it never runs in one: the system would end the extension.
Whether to offer a passphrase backup, and the words that ask for the passphrase and say what losing it means, are the
app's choice; the kit makes no backup on its own.

- ``PassphraseSealing``
- ``PassphraseStrength``
- ``SealedSecret``

### Stored keys

A ``KeyRing`` keeps any key type that conforms to ``StoredKey``, each type under a namespace of its own, and adds
its keys to the app's data wipe with ``KeyRing/wipeStep()``. ``IdentityStore`` is deprecated: it's a ring of
identities under its earlier name, and `KeyRing<Identity>` with the same namespace reads what it kept. NamusKitGroups
has an internal type also named `KeyRing`, which holds a group's epoch keys; it's a different type, and inside that kit
its own name shadows this one.

- ``KeyRing``
- ``StoredKey``
- ``IdentityStore``

### Install attestation

An ``InstallAttestation`` proves to a server, with App Attest, that requests come from a real install of the app on a
real device. Each proof is the install key's assertion over the request it goes with, and carries the key's
attestation beside it until the server knows the key: the first proof attests a new key, and the ones after carry
that attestation again. Both are over ``AttestationClientData`` the server builds too, under a label the app and its
server agree on. It takes the device's service through ``AppAttestService``, which throws
``AppAttestError``, and applies Apple's rules for keys itself: ``SystemAppAttest`` in an app, and NamusKitTesting's
`FakeAppAttest` in tests. Its ``InstallAttestation/wipeStep()`` adds it to the app's data wipe, which forgets the
key, so the next proof attests a new one.

- ``InstallAttestation``
- ``AttestationClientData``
- ``AppAttestService``
- ``AppAttestError``
- ``SystemAppAttest``

### Formats and errors

- <doc:DataFormats>
- ``IdentityError``
