package nostr

import "context"

// Signer signs events with one key that it holds and never gives out: a key in memory, a remote signer, or one on an
// operator's machine. Every relay part that publishes an event takes one, so none of them holds a secret key itself.
type Signer interface {
	// PublicKey is the signer's public key, as 64 lowercase hex digits.
	PublicKey() string
	// Sign returns event signed: its PubKey the signer's, its ID worked out from its fields (ComputeID), and its Sig
	// the signer's BIP-340 signature of that ID, so Verify accepts it. The event it's given doesn't change. It returns
	// an error, and no event, when it can't sign, as when ctx ends first.
	Sign(ctx context.Context, event Event) (Event, error)
}
