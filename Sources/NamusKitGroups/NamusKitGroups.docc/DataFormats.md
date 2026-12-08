# Data formats

The bytes this kit writes and the rules every member's device applies to them, so other implementations can take part
in the same groups.

## Overview

Groups are built from standard parts: Ed25519 (RFC 8032) signatures, HPKE (RFC 9180) through the Identity kit to seal
deliveries, ChaCha20-Poly1305 (RFC 8439) through the Identity kit's secret keys to seal messages, HKDF-SHA256
(RFC 5869) and SHA-256. Public identities and fingerprints are in their raw forms from the Identity kit. Dates are
milliseconds since 1970 as 8-byte big-endian signed integers; epochs are 8-byte big-endian unsigned integers.

### Records

A record is one signed change.

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 64 | the author's Ed25519 signature |
| rest | the fields, as TLV records |

Each field is its tag, then its value's length, both unsigned LEB128 varints, then the value. A tag appears at most once;
readers skip tags they don't know, which the signature still covers. The signature covers the ASCII label
`group-record-v1`, the version byte, then the fields. A record's identifier is the SHA-256 of the ASCII label
`group-record-id-v1` followed by the record's bytes, signature included. A record is at most 131,072 bytes.

| Tag | Field | Value |
|---|---|---|
| 1 | group | the group's 32-byte identifier; absent from a creation |
| 2 | parents | 1 to 64 record identifiers in strictly ascending byte order; absent from a creation |
| 3 | author | the author's 32-byte fingerprint |
| 4 | date | when it was made, by the author's clock |
| 5 | kind | 1 byte, below |
| 6 | subject | an addition's public identity (64 bytes), or the fingerprint a removal, promotion or demotion names |
| 7 | role | an addition's role: 1 for a member, 2 for an admin |
| 8 | name | UTF-8, at most 1,024 bytes |
| 9 | members | a creation's members: each a public identity (64 bytes) then a role byte, 1 to 1,000 of them, each once |
| 10 | nonce | a creation's 16 random bytes |
| 11 | epoch | a rotation's epoch, at least 1 |
| 12 | commitment | a rotation's 32-byte key commitment |

| Kind | Byte | Fields |
|---|---|---|
| create | 1 | nonce, name, members, which list the author as an admin |
| add | 2 | subject (public identity), role |
| remove | 3 | subject (fingerprint) |
| promote | 4 | subject (fingerprint) |
| demote | 5 | subject (fingerprint) |
| leave | 6 | none |
| rename | 7 | name |
| rotate key | 8 | epoch, commitment |

A group's identifier is its creation's record identifier. A record's parents are the records its author had seen that no
other record they'd seen followed. A record of a kind a reader doesn't know is part of the history and changes nothing.

### The history's order

A record joins a device's history once its parents have, and once its signature checks out with its author's public
identity, which a creation or an addition in the history gives. The records are put in one order: Kahn's topological
sort from the creation, taking, among the records whose parents are all placed, the earliest date, then the lowest
author fingerprint, then the lowest identifier, comparing bytes. Adding records never changes the order of those already
there.

### The rules

Records apply in that order, each checked against the group as the records before it left it. A record that breaks a
rule is skipped.

- A creation applies only as the first record. Its members join in the order listed, the creator first; no two share a
  signing key.
- Any other record's author must be a member. Adding, removing, promoting, demoting and renaming take an admin.
- An addition names someone who isn't a member and shares no member's signing key, while the group has fewer than 1,000
  members.
- A removal names another member: a member, or an admin the author outranks.
- A promotion names a member; a demotion names an admin the author outranks, or the author while another admin remains.
- Admins rank by the place in the order of the record that last made them admins: a creation's admins by their place
  in its list, the creator first. The earlier ranks higher.
- When the last admin leaves, the member who joined earliest becomes an admin.
- A rotation's epoch must be its rotation depth: the number of rotations on the longest path from the creation to it,
  itself included, counting every rotation record in the history.

Some records cancel others. A removal cancels every record by the member it removes that neither precedes nor follows it
in the graph of parents; a demotion cancels such records of its target that take an admin; a leave cancels such records
of the leaver. A cancelled record is skipped. When a record cancels one that already applied, the rules apply again from
the start without every record cancelled so far.

### Epochs and keys

The current epoch is the rotation in effect with the highest epoch, and among those the last in the order. A rotation's
key is sealed to its recipients: the group's members as the records it follows, and only those, leave them. A member
seals messages only with the current epoch's key, and only while its recipients are exactly the members.

A rotation commits to its key: the SHA-256 of the ASCII label `group-key-commitment-v1`, the group's identifier, the
epoch, then the key's 32 bytes. A device takes a key for a rotation only when it matches the commitment and the device is
one of the rotation's recipients.

### Deliveries

A delivery carries records and keys to one member.

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 32 | the group's identifier |
| varint | the number of records |
| … | each record: its length as an unsigned LEB128 varint, then its bytes, parents before children |
| varint | the number of keys, at most 256 |
| … | each key: its rotation's 32-byte record identifier, then the 32-byte key |

The whole is sealed to the recipient's public agreement key with the Identity kit's seal, with the ASCII associated data
`group-delivery-v1`. A device that doesn't hold a group keeps it only from a delivery that carries its creation and
makes it a member.

### Messages

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 32 | the group's identifier |
| 8 | the epoch |
| rest | the sealed part |

The sealed part is the Identity kit's secret-key seal, under the key HKDF-SHA256 derives from the epoch's key with the
info `group-message-key-v1` and no salt, with the 41 header bytes as associated data. Sealed inside: the sender's 32-byte
fingerprint, their 64-byte Ed25519 signature over the ASCII label `group-message-v1`, the header and the content, then
the content. A reader accepts a message only if the signature is the sender's and the sender is one of the recipients
of the rotation whose key opened it.

### What a store keeps

A group's file: a format version as an unsigned LEB128 varint (1), the group's identifier, then the records that joined,
in the history's order, and the records still waiting, each list a count followed by each record's length and bytes,
counts and lengths unsigned LEB128 varints. Its secret: a format-version byte (1), then the keys held and the keys
still waiting for their rotation, each list a count followed by each key's rotation identifier and the key.
