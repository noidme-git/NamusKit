# Test data

## nip44.vectors.json

NIP-44 version 2's published test vectors, unchanged: the file `nip44.vectors.json` in
[github.com/paulmillr/nip44](https://github.com/paulmillr/nip44/blob/main/nip44.vectors.json), as of commit
`1f8dba1707d065b39329b75012a13a6d1d8124f5` ("Update spec."), the last that changed it. Its SHA-256 is
`269ed0f69e4c192512cc779e78c555090cebc7c785b609e338a62afc3ce25040`, the checksum the NIP-44 specification publishes for
implementations to test against; the tests check it before they read the file.

Neither that repository nor the specification states a licence for the file. The repository's
[THIRD-PARTY-NOTICES.md](../../../THIRD-PARTY-NOTICES.md) says so too, beside the Swift kits' copy of the same vectors.

The tests read every section: the conversation keys, valid and invalid; the message keys; the padded lengths; the
payloads, each encrypted with its nonce and decrypted again; the long messages, by their checksums; and the lengths
and payloads to refuse. The secret keys in the file are NIP-44's published examples, not keys of anyone's.

## BIP-340's vectors

The signing tests read BIP-340's `test-vectors.csv` where package nostr keeps it,
[`../../nostr/testdata`](../../nostr/testdata/README.md), rather than a second copy.
