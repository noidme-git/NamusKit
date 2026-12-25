// Package nostr reads and checks Nostr's wire values on a relay: events (NIP-01), read strictly and verified by their
// BIP-340 signatures, their tags (with NIP-13's proof of work and NIP-40's expiration), the filters a request
// carries, addresses of replaceable and addressable events, the reasons a relay gives when it refuses, the
// messages a client and a relay exchange, from both ends: a client writes its REQ, CLOSE, EVENT and AUTH and reads a
// relay's EVENT, EOSE, CLOSED, NOTICE, OK and AUTH; a relay reads a client's REQ, COUNT (NIP-45), CLOSE and EVENT,
// and writes its EVENT, with a stored event's own bytes, EOSE, CLOSED, NOTICE, OK and COUNT; and the login event a
// client signs to answer a relay's AUTH (NIP-42). Every other relay package reads and writes Nostr through this one,
// so each rule has one owner.
//
// It reads JSON through package strict: every key exactly, none twice at any depth, and every value of its field's
// type, so what this package reads is what any other strict reader of the same bytes reads. A refusal is a
// strict.Errors, each with its JSON path and its Problem: strict's own, or one this package declares, which it gathers
// with a strict.Collector, so they keep strict's bounds.
//
// It works on values only: no I/O, no clock and no logging. Its signature check is for public data only (an event's
// key, ID and signature), and isn't constant time; nothing here signs or holds a secret key. A part that publishes
// takes a Signer, which holds its key elsewhere.
//
// Level: atom.
package nostr
