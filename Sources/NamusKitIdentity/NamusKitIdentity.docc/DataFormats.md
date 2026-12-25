# Data formats

The bytes this kit writes, so other implementations can read and write them.

## Overview

Every format starts with a version byte where it can change, and each is built from standard parts: Ed25519
(RFC 8032), X25519 (RFC 7748), HKDF-SHA256 (RFC 5869), ChaCha20-Poly1305 (RFC 8439) and HPKE (RFC 9180). Data whose
first byte isn't a version this kit reads throws ``IdentityError/unsupportedVersion``. That byte alone can't tell a
newer format from data of another kind, so ask for an update only when something else agrees, such as a version the
other side announced.

### Keys and signatures

| Value | Raw form | Text form |
|---|---|---|
| ``VerifyingKey`` | 32 bytes, canonical, not of small order | unpadded base64url |
| ``PublicAgreementKey`` | 32 bytes, canonical, not of small order | unpadded base64url |
| ``Signature`` | 64 bytes | unpadded base64url |
| ``PublicIdentity`` | format version (1), verifying key, then agreement key: 65 bytes | unpadded base64url, 87 characters |
| ``Fingerprint`` | 32 bytes | 64 lowercase hexadecimal digits |
| ``SigningKey`` | the 32-byte seed | none: it's secret |
| ``PrivateAgreementKey`` | 32 bytes | none: it's secret |
| ``SecretKey`` | 32 bytes | none: it's secret |

Text is decoded only in its canonical form: no padding, the URL-safe alphabet only, and no stray bits. The `Codable`
form of each public value is its text form as a JSON string.

### Fingerprint

SHA-256 over the ASCII label `identity-fingerprint-v1`, the verifying key's 32 bytes and the agreement key's 32 bytes.

### Message sealed to a public agreement key

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 32 | the HPKE encapsulated key |
| rest | the HPKE ciphertext, ending in its 16-byte tag |

HPKE in base mode with DHKEM(X25519, HKDF-SHA256), HKDF-SHA256 and ChaCha20-Poly1305, the `info` the ASCII string
`sealed-message-v1`, and the caller's associated data as the AEAD's associated data.

### Message sealed to an identity

``Identity/seal(_:to:authenticating:)`` uses the same framing and HPKE suite with the `info` the ASCII string
`signed-message-v1`, so neither kind of sealed message opens as the other. The plaintext inside:

| Bytes | Content |
|---|---|
| 65 | the sender's public identity in its raw form |
| 64 | the sender's Ed25519 signature |
| rest | the message |

The signature covers the ASCII label `signed-message-v1`, the sender's fingerprint, the recipient's fingerprint, the
associated data's length as an 8-byte big-endian integer, the associated data, then the message. The caller's
associated data is also the AEAD's associated data. The recipient opens it only if the signature verifies with its own
fingerprint as the recipient's.

### Data sealed with a secret key

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 12 | the random nonce |
| rest | the ChaCha20-Poly1305 ciphertext, ending in its 16-byte tag |

The caller's associated data is the AEAD's associated data.

### Shared and derived keys

``PrivateAgreementKey/sharedKey(with:info:salt:)`` is HKDF-SHA256 over the X25519 shared secret with the caller's
salt and info, 32 bytes long; an all-zero shared secret is refused. ``Identity/sharedKeys(with:info:)`` is the same
with no salt and an info of the ASCII label `identity-shared-keys-v1`, the fingerprint of the side that seals, the
fingerprint of the side that opens, then the caller's info. ``SecretKey/derivedKey(info:salt:)`` is HKDF-SHA256 over
the key's 32 bytes with the caller's salt and info, 32 bytes long. An empty salt is HKDF's default.

### Stored keys

A ``KeyRing`` keeps each key under the secret key `<namespace>/<name>`: the key type's ``StoredKey/storedFormat``
byte, then its ``StoredKey/storedBytes``. The names live under `<namespace>` as a JSON array of strings in ascending
order. A namespace is never empty and has no slash, so two rings never share a key.

| Key | Format byte | Stored bytes |
|---|---|---|
| ``Identity`` | 1 | the signing key's 32-byte seed, then the private agreement key's 32 bytes |
| ``SigningKey`` | 1 | the key's 32-byte seed |

The identity store of earlier versions kept identities in this layout, under the namespace `identities` by default,
so a `KeyRing<Identity>` with the store's namespace reads them as they are.
