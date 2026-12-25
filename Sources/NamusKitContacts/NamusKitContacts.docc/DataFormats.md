# Data formats

The bytes this kit writes, so other implementations can read and write them.

## Overview

Invites, messages and safety numbers are built from standard parts: Ed25519 (RFC 8032) for signatures, HPKE (RFC 9180)
through the Identity kit for sealing, unpadded base64url (RFC 4648 §5) for text, and SHA-512 (FIPS 180-4) for safety
numbers.

### Fields

The fields of invites and messages are TLV records: each is its tag, then its value's length, both unsigned LEB128
varints, then the value. A tag appears at most once. Readers skip tags they don't know, so a newer writer can add
fields; a change older readers must not miss takes a new version.

Dates are whole seconds since 1970 as 8-byte big-endian signed integers. Names are UTF-8, at most 1,024 bytes, cleaned
by the reader; app data is at most 1,024 bytes. Public identities are in their raw form from the Identity kit.

### Invite

At most 2,048 bytes, signed by the inviter:

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 64 | the Ed25519 signature |
| rest | the fields |

The signature covers the ASCII label `contact-invite-v1`, the version byte, then the fields.

| Tag | Field | Value |
|---|---|---|
| 1 | identifier | 16 bytes, random |
| 2 | public identity | the inviter's |
| 3 | expiration date | a date |
| 4 | name | optional |
| 5 | app data | optional |

An invite link is the format's scheme, host and path, then `#` and the invite in unpadded base64url.

### Message

The fields, sealed to the recipient with the Identity kit's signed sealing (`Identity.seal(_:to:authenticating:)`) and
associated data `contact-message-v1`: the sender signs for that one recipient, and only the recipient can open it. A
sealed message is at most 8,192 bytes.

| Tag | Field | Value |
|---|---|---|
| 1 | kind | 1 byte: 1 for a request, 2 for an acceptance |
| 2 | request identifier | 16 bytes: the request, or the one an acceptance accepts |
| 3 | date | a date, by the sender's clock: when the request or acceptance was made |
| 4 | send date | a date, by the sender's clock: when this copy was sent, never before the date |
| 5 | name | optional |
| 6 | app data | optional |
| 7 | invite | optional, requests only: the recipient's invite the request was made with |

A kind a reader doesn't know comes from a newer version; an invite that doesn't parse is dropped, and the request stands
without it. A request sent again keeps its identifier and date, and only its send date moves on. A reader applies each
message once: the same sender, kind and request identifier is the same message. A request dated before the newest
request already applied from its sender changes nothing, whether or not the sender is a contact, and from a contact, a
copy sent no later than the newest message already applied from them changes nothing. An acceptance counts only if it
names a request the reader sent its sender.

### Planned changes

The signed layout of invites, its field reader and name cleaning are not yet owned by one kit: the Groups kit signs its
records with its own copy of the same layout, and cleans group names with its own, older copy of the name rule, which
still keeps a name made only of marks, variation selectors or joiners. Each is due to move to one owner, the signed
layout to the Identity kit, the field reader to the Wire kit and name cleaning to the Core or Wire kit, and both copies
go. When the signed layout moves, its label gets a length prefix, so one format's label and fields can never
read as another's; that changes the signed bytes, so it takes a new format version.

### Safety number

For each of the two identities, SHA-512 over the ASCII label `safety-number-v1` and the identity's 32-byte fingerprint,
then 5,199 more rounds of SHA-512 over the previous 64-byte digest and the fingerprint. The digest's first 30 bytes, in
six big-endian groups of five bytes, each taken modulo 100,000 and written as five decimal digits with leading zeros,
make 30 digits. The number is the two identities' digits ordered by fingerprint, comparing raw bytes, the lower first.

### Stored contacts

A ``ContactStore`` keeps its state in one file: the format version as an unsigned LEB128 varint (2), then a JSON
document with the contacts, the pending requests, the messages already handled and the requests it sent.
Readers ignore keys they don't know and leave out records whose keys don't parse. Version 1 also held the fingerprints
the person blocked: it's still read, and they're left behind, as the app's block list keeps them now. A reader of
version 1 refuses version 2 as newer.
