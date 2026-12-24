// Package access holds a relay's write-policy rules about who may write and how much: the spam table's proof-of-work
// floor, the authors a kind takes, the ban list, and the rate each network and each key may write at. Each is one
// step of a profile's chain (package chain), made by the constructor Register adds to a profile's Registry, from its
// options as the profile gives them:
//
//   - "pow" takes an event of its kinds only with as much proof of work (NIP-13) as its floors ask, and a floor may
//     ask more of keys the relay first saw a short time ago, or never;
//   - "authors" takes an event of a kind only from the keys a list allows, or refuses those a list denies, as a
//     relay takes its moderators' labels and its operators' documents from them alone;
//   - "bans" refuses what the relay's ban list (package bans) bans: an event's author, its address, the event, a blob
//     it names by hash, and a vanished key's events dated before it vanished;
//   - "rate" paces the events of each network and of each key with token buckets (package ratelimit), and spends a
//     token only when the chain reaches it, so an event an earlier rule refused spends none.
//
// Each refuses in its options' words, or its own neutral ones, with the rule "<id>" or "<id>.<why>", so a client
// words the refusal in its user's language; a chain gives the rule to the sender only when its profile's reasons ask
// for rule references. The words never repeat what the event holds. A rule names no app: kinds, keys, floors and
// rates are its options'.
//
// A rule reads the time from the event's Input, and keeps no state between events but a rate's buckets, which start
// full each time a profile is built. It does no I/O and no logging.
//
// Level: molecule.
package access
