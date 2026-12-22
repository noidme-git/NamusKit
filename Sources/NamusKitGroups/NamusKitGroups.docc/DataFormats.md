# Data formats

The bytes this kit writes and the rules every member's device applies to them, so other implementations can take part
in the same groups.

## Overview

Groups are built from standard parts: Ed25519 (RFC 8032) signatures, HPKE (RFC 9180) through the Identity kit to sign
and seal deliveries, ChaCha20-Poly1305 (RFC 8439) through the Identity kit's secret keys to seal messages, HKDF-SHA256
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
| 6 | subject | an addition's public identity (65 bytes), or the fingerprint a removal, promotion or demotion names |
| 7 | role | an addition's role: 1 for a member, 2 for an admin |
| 8 | name | UTF-8, at most 1,024 bytes |
| 9 | members | a creation's members: each a public identity (65 bytes) then a role byte, 1 to 1,000 of them, each once |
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
other record they'd seen followed. A record's date is its author's clock when they made it, and nothing else: it orders
records made at the same time, and is never used to decide when a key goes.

A record of a kind a reader doesn't know is part of the history and changes nothing it relies on. Kinds below 128 are
for changes an older reader can safely ignore, such as profile details. Kinds from 128 up are critical: they may change
who's in the group or who holds its key, such as a ban. A reader that finds a critical kind it doesn't know in effect
keeps reading the group and opening its messages, but neither seals messages nor rotates the key until it's updated,
so it never seals a key to someone a newer reader took out. Of the changes it might make, it makes only one: leaving,
which takes only its own identity out and needs no key.

### The history's order

A record joins a device's history once its parents have, and once its signature checks out with its author's public
identity, which a creation or an addition in the history gives. A record that waits is checked on arrival when its
author's identity is known already, and a device keeps only so many waiting records, by count and by bytes: those that
waited first stay, and new ones past the limit are dropped. The records are put in one order: Kahn's topological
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
in the graph of parents, except a leave; a demotion cancels such records of its target that take an admin; a leave
cancels such records of the leaver, except another leave. A cancelled record is skipped. When a record cancels one that already applied, the rules apply again from
the start without every record cancelled so far.

### Epochs and keys

The current epoch is the rotation in effect with the highest epoch, and among those the last in the order. A rotation's
key is sealed to its recipients: the group's members as the records it follows, and only those, leave them. A member
seals messages only with the current epoch's key, and only while its recipients are exactly the members.

Two members can rotate at once, so one epoch can have several rotations in effect, each with its own key; a message
names the key that sealed it.

A rotation commits to its key: the SHA-256 of the ASCII label `group-key-commitment-v1`, the group's identifier, the
epoch, then the key's 32 bytes. A device takes a key for a rotation only when it matches the commitment and the device is
one of the rotation's recipients. It keeps a few candidate keys for a rotation that hasn't arrived, and takes the one
that matches.

A key's identifier is the first 16 bytes of the key HKDF-SHA256 derives from it with the info `group-message-key-id-v1`
and no salt. A device keeps the current epoch's keys, and an earlier epoch's while it's within the number of previous
epochs it keeps and less than the lifetime has passed since the device itself learned of the first newer epoch, by its
own clock. It remembers the identifiers of the keys it drops, so it refuses them if they're delivered again and knows a
message sealed with one will never open.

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

The whole is signed by the sender and sealed to the recipient with the Identity kit's seal between identities, with the
ASCII associated data `group-delivery-v1`, so the recipient learns who sent it. A device takes a delivery only from
someone who is a member of its group before or after its records. A delivery that makes the device's identity a member,
of a group it doesn't hold or of one it had left, is kept only once the person accepts it; for a group it doesn't hold,
it must carry the group's creation.

### Messages

| Bytes | Content |
|---|---|
| 1 | format version: 1 |
| 32 | the group's identifier |
| 8 | the epoch |
| 16 | the identifier of the key that sealed it |
| rest | the sealed part |

The sealed part is the Identity kit's secret-key seal, under the key HKDF-SHA256 derives from the epoch's key with the
info `group-message-key-v1` and no salt, with the 57 header bytes as associated data. Sealed inside: the sender's 32-byte
fingerprint, their 64-byte Ed25519 signature over the ASCII label `group-message-v1`, the header and the content, then
the content. A reader accepts a message only if the signature is the sender's and the sender is one of the recipients
of the rotation whose key opened it.

### What a store keeps

Both a group's file and its secret start with a format version as an unsigned LEB128 varint (1); counts and lengths are
unsigned LEB128 varints. The file then holds the group's identifier, the records that joined, in the history's order,
and the records still waiting, each list a count followed by each record's length and bytes. The secret then holds four
lists, each a count followed by its entries: the keys held and the keys still waiting for their rotation (a rotation
identifier and the key), when the device learned of each rotation in effect (a rotation identifier and milliseconds
since 1970 as an 8-byte big-endian signed integer), and the keys it dropped (a rotation identifier and the key's
identifier).

### Limits of this version

A group's history keeps every record, and every change rewrites the group's file and folds the whole history again. A
new member, and a member who asks for the history, receives every record, so they learn every past member's public
identity. A creation names every first member, 66 bytes each, and goes to each of them. Members can add records
without bound; deliveries from people outside the group are refused. A signed checkpoint that lets old records go is
planned, as a new critical record kind.
