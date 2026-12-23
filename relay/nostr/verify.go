package nostr

import (
	"encoding/hex"

	"github.com/noidme-git/NamusKit/relay/nostr/internal/bip340"
)

// Verify checks the event as a relay must before it keeps or serves it: that its ID is ComputeID, the hash of its
// fields, and that its signature is its public key's BIP-340 signature of that ID. It returns WrongID or BadSignature,
// in that order, or nil when both hold.
//
// It works on public data only (an event's key, ID and signature, which anyone may read), with math/big, which isn't
// constant time: never give it a secret. It multiplies points of the curve, which costs far more than ParseEvent, so
// a caller refuses what it can before it verifies.
func (e Event) Verify() error {
	if e.ComputeID() != e.ID {
		return WrongID
	}
	if !isLowercaseHex(e.PubKey, 64) || !isLowercaseHex(e.Sig, 128) {
		return BadSignature
	}
	publicKey, _ := hex.DecodeString(e.PubKey)
	id, _ := hex.DecodeString(e.ID)
	signature, _ := hex.DecodeString(e.Sig)
	if !bip340.Verify(publicKey, id, signature) {
		return BadSignature
	}
	return nil
}
