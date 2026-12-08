# Data formats

The bytes this kit writes, so other implementations can read and write them.

## Overview

Invites and messages share one signed layout, built from standard parts: Ed25519 (RFC 8032) for signatures, HPKE
(RFC 9180) through the Identity kit for sealing, unpadded base64url (RFC 4648 §5) for text, and SHA-512 (FIPS 180-4) for
safety numbers.

### Signed records

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 64 | the Ed25519 signature |
| rest | the fields, as TLV records |

Each record is its tag, then its value's length, both unsigned LEB128 varints, then the value. A tag appears at most
once. Readers skip tags they don't know, so a newer writer can add fields; a change older readers must not miss takes a
new version. The signature covers the format's ASCII label, the version byte, then the records, so a signature made for
one format never checks out as another.

Dates are whole seconds since 1970 as 8-byte big-endian signed integers. Names are UTF-8, at most 1,024 bytes, cleaned
by the reader; app data is at most 1,024 bytes. Public identities and fingerprints are in their raw forms from the
Identity kit.

### Invite

Signed records under the label `contact-invite-v1`, signed by the inviter, at most 2,048 bytes.

| Tag | Field | Value |
|---|---|---|
| 1 | identifier | 16 bytes, random |
| 2 | public identity | the inviter's |
| 3 | expiration date | a date |
| 4 | name | optional |
| 5 | app data | optional |

An invite link is the format's scheme, host and path, then `#` and the invite in unpadded base64url.

### Message

Signed records under the label `contact-message-v1`, signed by the sender, then sealed to the recipient's public
agreement key with associated data `contact-message-v1`. A sealed message is at most 8,192 bytes.

| Tag | Field | Value |
|---|---|---|
| 1 | kind | 1 byte: 1 for a request, 2 for an acceptance |
| 2 | request identifier | 16 bytes: the request, or the one an acceptance accepts |
| 3 | sender | the sender's public identity |
| 4 | recipient | the recipient's fingerprint |
| 5 | date | a date, by the sender's clock |
| 6 | name | optional |
| 7 | app data | optional |
| 8 | invite | optional, requests only: the recipient's invite the request was made with |

A reader accepts a message only if the signature is the sender's and the recipient is the reader. A kind it doesn't
know comes from a newer version. The same sender and request identifier is the same request: a reader acts on it once.

### Safety number

For each of the two identities, SHA-512 over the ASCII label `safety-number-v1` and the identity's 32-byte fingerprint,
then 5,199 more rounds of SHA-512 over the previous 64-byte digest and the fingerprint. The digest's first 30 bytes, in
six big-endian groups of five bytes, each taken modulo 100,000 and written as five decimal digits with leading zeros,
make 30 digits. The number is the two identities' digits ordered by fingerprint, comparing raw bytes, the lower first.

### Stored contacts

A ``ContactStore`` keeps its state in one file: the format version as an unsigned LEB128 varint (1), then a JSON
document with the contacts, the pending requests, the request messages already handled and the blocked fingerprints.
Readers ignore keys they don't know and leave out records whose keys don't parse.
