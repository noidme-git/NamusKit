package contract

import "time"

// KnownKeys says whether a relay knows a key: one that has logged in to the relay's gate (NIP-42, with an
// attestation where the instance asks for one), or that has an event the relay accepted. A server that takes uploads
// only from keys its relay knows asks it, so a new seller's first photo, uploaded before their first listing, passes
// once they have logged in.
type KnownKeys interface {
	// IsKnown reports whether the relay knows key, a public key as 64 lowercase hex digits, at now: it may know a
	// key only for a while, as a login lasts. A key it can't vouch for, as when its store fails, isn't known.
	IsKnown(key string, now time.Time) bool
}
