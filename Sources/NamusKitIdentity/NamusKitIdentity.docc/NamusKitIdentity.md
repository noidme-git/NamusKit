# ``NamusKitIdentity``

Keys, signatures, sealing and identities for an app, built on CryptoKit.

## Overview

An ``Identity`` is a ``SigningKey`` and a ``PrivateAgreementKey`` kept together. Its ``PublicIdentity`` is what other
people get: a ``VerifyingKey`` that checks its signatures, a ``PublicAgreementKey`` that messages are sealed to, and a
``Fingerprint`` that tells it apart. An ``IdentityStore`` keeps identities in a secret store, such as the keychain.

Each key does its own job, so the code reads the same everywhere:

- A ``SigningKey`` signs, and its ``VerifyingKey`` checks with ``VerifyingKey/isValidSignature(_:for:)``.
- A ``PublicAgreementKey`` seals with ``PublicAgreementKey/seal(_:authenticating:)`` (HPKE), and its
  ``PrivateAgreementKey`` opens with ``PrivateAgreementKey/open(_:authenticating:)``.
- A ``SecretKey`` seals and opens with ChaCha20-Poly1305 and derives further keys with HKDF.

Public values have a raw form (`rawRepresentation`), a text form in unpadded base64url, and a `Codable` form, so they
travel in binary frames, links, QR codes and JSON alike. Private keys never show themselves in descriptions or
mirrors.

## Topics

### Essentials

- <doc:GettingStarted>
- ``Identity``
- ``PublicIdentity``
- ``Fingerprint``
- ``IdentityStore``

### Signing

- ``SigningKey``
- ``VerifyingKey``
- ``Signature``

### Sealing and key agreement

- ``PrivateAgreementKey``
- ``PublicAgreementKey``
- ``SecretKey``

### Formats and errors

- <doc:DataFormats>
- ``IdentityError``
