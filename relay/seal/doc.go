// Package seal holds the secret keys of the relay parts that sign and open: a LocalHolder keeps one secp256k1 key
// that a key file holds, signs events with it (BIP-340), agrees NIP-44 version 2 conversation keys with other keys,
// and never gives it out. A ConversationKey encrypts text into NIP-44 payloads and decrypts them, within Limits that
// match the Swift kits'.
//
// A part that signs or opens takes a KeyHolder, the seam a LocalHolder fills, as a holder kept elsewhere may, and
// package sealtest's Holder in tests. A LocalHolder checks each signature it makes with package nostr's Verify, which
// works on public data, before it gives it out.
//
// It works on secrets, so it works in constant time: the time signing or agreeing a key takes doesn't depend on the
// key or the nonce. It multiplies points itself, with complete addition formulas over the constant-time field and
// scalar arithmetic of decred's secp256k1 module, the one package of this module that may import it, and uses none
// of that module's variable-time (NonConst) functions. Its ChaCha20 is written here, as Go's standard library keeps
// its own internal, and a payload's MAC is checked in constant time before anything is decrypted.
//
// It's a molecule: it reads its randomness from the io.Reader it's given and nothing else, and does no I/O. A
// command reads the key file (package keyfile) and hands its bytes to NewLocalHolder.
//
// Level: molecule.
package seal
