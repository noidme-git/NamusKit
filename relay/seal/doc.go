// Package seal holds the secret keys of the relay parts that sign and open: a LocalHolder keeps one secp256k1 key
// that a key file holds, signs events with it (BIP-340) and never gives it out.
//
// It works on secrets, so it works in constant time: the time signing takes doesn't depend on the key or the nonce.
// It multiplies points itself, with complete addition formulas over the constant-time field and scalar arithmetic
// of decred's secp256k1 module, the one package of this module that may import it, and uses none of that module's
// variable-time (NonConst) functions. It checks each signature it makes with package nostr's Verify, which works on
// public data, before it gives it out.
//
// It's a molecule: it reads its randomness from the io.Reader it's given and nothing else, and does no I/O. A
// command reads the key file (package keyfile) and hands its bytes to NewLocalHolder.
//
// Level: molecule.
package seal
