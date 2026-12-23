// Package nostr reads and checks Nostr's wire values on a relay: events (NIP-01), read strictly and verified by their
// BIP-340 signatures, the filters a request carries, and addresses of replaceable and addressable events. Every
// other relay package reads Nostr through this one, so each rule has one owner.
//
// It reads JSON through package strict: every key exactly, none twice at any depth, and every value of its field's
// type, so what this package reads is what any other strict reader of the same bytes reads. A refusal is a
// strict.Errors, each with its JSON path and its Problem: strict's own, or one this package declares.
//
// It works on values only: no I/O, no clock and no logging. Its signature check is for public data only (an event's
// key, ID and signature), and isn't constant time; nothing here signs or holds a secret key.
//
// Level: atom.
package nostr
