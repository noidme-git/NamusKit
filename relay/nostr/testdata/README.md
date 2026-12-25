# Test data

## bip340-test-vectors.csv

BIP-340's published test vectors for Schnorr signatures on secp256k1, unchanged: the file `bip-0340/test-vectors.csv`
in [github.com/bitcoin/bips](https://github.com/bitcoin/bips/blob/master/bip-0340/test-vectors.csv), as of commit
`200f9b26fe0a2f235a2af8b30c4be9f12f6bc9cb` ("bip340: Allow variable-length messages"). Its SHA-256 is
`34c9d1d9c3a88d524bc80778540dc43f8306ec249a7485293063c376db851c2d`.

BIP-340, by Pieter Wuille, Jonas Nick and Tim Ruffing, is under the 2-clause BSD licence. The repository's
[THIRD-PARTY-NOTICES.md](../../../THIRD-PARTY-NOTICES.md) carries the notice.

The tests of `internal/bip340` read every row: each public key, message and signature, and whether BIP-340 says it
verifies; and for each row with a secret key, the public key and the signature, byte for byte, that BIP-340's Sign
gives from it with the row's auxiliary randomness. The secret keys and auxiliary randomness in the file are BIP-340's
published examples, not keys of anyone's.
