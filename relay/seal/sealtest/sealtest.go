// Package sealtest is test support for the packages that take a seal.KeyHolder: a Holder whose key is worked out from
// a short seed, as nostrtest's Signer's is, so a test names its people ("alice", "bob") and a seed is the same person
// in nostrtest, here and in the Swift kits' test support. It signs and agrees keys with seal's own LocalHolder, and
// fails every call with the error a test gives it, so a test sees how a part handles a holder that can't sign.
//
// Its keys are public: anyone who knows a seed has its key. So only tests and other test support import it, which
// the layout tests check.
//
// Level: molecule.
// Test support.
package sealtest

import (
	"context"
	"encoding/hex"
	"sync"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
)

// Holder is a seal.KeyHolder for tests, with the key a seed works out. It signs with BIP-340's auxiliary randomness
// all zero, which BIP-340 allows, so the same event signed twice has the same signature, the one nostrtest's Signer
// gives for the same seed. It's safe to use from several goroutines.
type Holder struct {
	local   *seal.LocalHolder
	mu      sync.Mutex
	failure error
}

// NewHolder makes the holder of the key seed works out (nostrtest.SecretKey). A seed that doesn't give a key, which
// happens with a chance below 2^-127, panics: choose another.
func NewHolder(seed string) *Holder {
	local, err := seal.NewLocalHolder(hex.AppendEncode(nil, nostrtest.SecretKey(seed)), zeros{})
	if err != nil {
		panic("sealtest: the seed " + seed + " doesn't make a secp256k1 key; choose another")
	}
	return &Holder{local: local}
}

// FailWith makes every call from now on return err and do nothing else, until it's given nil.
func (h *Holder) FailWith(err error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.failure = err
}

// failed is the error FailWith gave, or nil.
func (h *Holder) failed() error {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.failure
}

// PublicKey is the holder's public key, as 64 lowercase hex digits.
func (h *Holder) PublicKey() string {
	return h.local.PublicKey()
}

// Sign returns event signed by the holder's key, as seal.LocalHolder signs it, or the error FailWith gave.
func (h *Holder) Sign(ctx context.Context, event nostr.Event) (nostr.Event, error) {
	if err := h.failed(); err != nil {
		return nostr.Event{}, err
	}
	return h.local.Sign(ctx, event)
}

// ConversationKey is the conversation key the holder's key shares with peer, as seal.LocalHolder agrees it, or the
// error FailWith gave.
func (h *Holder) ConversationKey(ctx context.Context, peer string) (seal.ConversationKey, error) {
	if err := h.failed(); err != nil {
		return seal.ConversationKey{}, err
	}
	return h.local.ConversationKey(ctx, peer)
}

// zeros reads as an endless run of zero bytes.
type zeros struct{}

// Read fills data with zeros.
func (zeros) Read(data []byte) (int, error) {
	clear(data)
	return len(data), nil
}
