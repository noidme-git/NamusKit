package sealtest

import (
	"encoding/hex"
	"errors"
	"fmt"
	"maps"
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
)

// ConformanceKey is a person's key as the conformance files the Go and Swift sides trade give it: the public key in
// hex and as an npub and, in the Swift kits' files only, the secret key in hex and as an nsec. This module's files
// leave the secret key out, since the seed the file names the person by already gives it.
type ConformanceKey struct {
	SecretKey string `json:"secretKey,omitempty"`
	PublicKey string `json:"publicKey"`
	NSec      string `json:"nsec,omitempty"`
	NPub      string `json:"npub"`
}

// ConformanceKeys are a conformance file's people's keys, each under the seed its key is worked out from, as
// NewHolder works it out.
type ConformanceKeys map[string]ConformanceKey

// NewConformanceKeys is the keys of seeds as this module's files give them: each public key and npub, and no secret
// key. Like NewHolder, it panics for a seed that doesn't give a key.
func NewConformanceKeys(seeds ...string) ConformanceKeys {
	keys := ConformanceKeys{}
	for _, seed := range seeds {
		publicKey := NewHolder(seed).PublicKey()
		npub, err := seal.EncodeNPub(publicKey)
		if err != nil {
			panic("sealtest: the seed " + seed + "'s key has no npub: " + err.Error())
		}
		keys[seed] = ConformanceKey{PublicKey: publicKey, NPub: npub}
	}
	return keys
}

// PublicKey is the public key the file gives the person seed names, or an error when it gives none.
func (k ConformanceKeys) PublicKey(seed string) (string, error) {
	key, ok := k[seed]
	if !ok {
		return "", fmt.Errorf("no key for %q", seed)
	}
	return key.PublicKey, nil
}

// Check returns every way a key isn't the one its seed works out, in each form the file gives it, joined, in the
// seeds' order. It names seeds, never keys.
func (k ConformanceKeys) Check() error {
	var problems []error
	for _, seed := range slices.Sorted(maps.Keys(k)) {
		problems = append(problems, k[seed].check(seed))
	}
	return errors.Join(problems...)
}

// check returns an error naming seed when key isn't the one seed works out, in any form it gives.
func (key ConformanceKey) check(seed string) error {
	if key.PublicKey != NewHolder(seed).PublicKey() {
		return fmt.Errorf("%s: the public key isn't the seed's", seed)
	}
	if read, err := seal.DecodeNPub(key.NPub); err != nil || read != key.PublicKey {
		return fmt.Errorf("%s: the npub isn't the public key's (%v)", seed, err)
	}
	if key.SecretKey != "" && key.SecretKey != hex.EncodeToString(nostrtest.SecretKey(seed)) {
		return fmt.Errorf("%s: the secret key isn't the seed's", seed)
	}
	if key.NSec != "" {
		holder, err := seal.NewLocalHolder([]byte(key.NSec), zeros{})
		if err != nil || holder.PublicKey() != key.PublicKey {
			return fmt.Errorf("%s: the nsec isn't the seed's key (%v)", seed, err)
		}
	}
	return nil
}
