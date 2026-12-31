// Package nostrtest is test support for the packages that read or make Nostr events: a Signer whose key is worked out
// from a short seed, the same on every run, so a test names its people ("alice", "bob") and compares their keys and
// signatures from one run to the next. The seeds work keys out as the Swift kits' test support does, so a seed is the
// same person on both sides of a conformance check. And JSON, which writes an event a test made by hand as a relay
// that stored it gives it, for a reader that checks no signature.
//
// Its keys are public: anyone who knows a seed has its key. It signs on math/big, which isn't constant time. So it
// signs for tests only, and only tests and other test support import it, which the layout tests check.
//
// Level: molecule.
// Test support.
package nostrtest

import (
	"cmp"
	"context"
	"crypto/hkdf"
	"crypto/sha256"
	"encoding/hex"
	"strings"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/internal/bip340"
)

// Signer signs events with a key worked out from a seed. It satisfies nostr.Signer, and signs with BIP-340's
// auxiliary randomness all zero, which BIP-340 allows, so the same event signed twice has the same signature.
type Signer struct {
	secretKey []byte
	publicKey string
}

// SecretKey is the secret key seed works out: HKDF-SHA256 of the seed, with the salt "test seed" and the info
// "nostr private key", 32 bytes, as NewSigner takes it and the Swift kits' test support works it out. A test gives
// it to a holder of its own, such as seal's; like every key here, it's public.
func SecretKey(seed string) []byte {
	secretKey, err := hkdf.Key(sha256.New, []byte(seed), []byte("test seed"), "nostr private key", 32)
	if err != nil {
		panic("nostrtest: HKDF-SHA256 gives 32 bytes: " + err.Error())
	}
	return secretKey
}

// NewSigner makes the signer whose key seed works out (SecretKey), taken as a secp256k1 secret key. A seed that
// doesn't give one, which happens with a chance below 2^-127, panics: choose another.
func NewSigner(seed string) Signer {
	secretKey := SecretKey(seed)
	publicKey, err := bip340.PublicKey(secretKey)
	if err != nil {
		panic("nostrtest: the seed " + seed + " doesn't make a secp256k1 key; choose another")
	}
	return Signer{secretKey: secretKey, publicKey: hex.EncodeToString(publicKey)}
}

// PublicKey is the signer's public key, as 64 lowercase hex digits.
func (s Signer) PublicKey() string {
	return s.publicKey
}

// Sign returns event signed by the signer's key, as nostr.Signer says, with nil tags as an empty list, as ParseEvent
// reads them. It returns ctx's error when ctx has ended.
func (s Signer) Sign(ctx context.Context, event nostr.Event) (nostr.Event, error) {
	if err := ctx.Err(); err != nil {
		return nostr.Event{}, err
	}
	event.PubKey = s.publicKey
	if event.Tags == nil {
		event.Tags = [][]string{}
	}
	event.ID = event.ComputeID()
	id, _ := hex.DecodeString(event.ID)
	signature, err := bip340.Sign(s.secretKey, id, make([]byte, 32))
	if err != nil {
		return nostr.Event{}, err
	}
	event.Sig = hex.EncodeToString(signature)
	return event, nil
}

// JSON is event's JSON as a relay that stored it gives it, for a test of a reader that checks no signature: an ID or
// a signature the event leaves empty is written as zeros, so nostr.ParseEvent reads the event back.
func JSON(event nostr.Event) []byte {
	event.ID = cmp.Or(event.ID, strings.Repeat("0", 64))
	event.Sig = cmp.Or(event.Sig, strings.Repeat("0", 128))
	written, _ := event.MarshalJSON() // it writes into memory: nothing to fail
	return written
}
