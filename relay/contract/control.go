package contract

import (
	"context"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Evicter drops events and blobs from what a relay service keeps and serves, as a takedown or a request to vanish
// asks: a search index, or a matcher's counts. Such a service follows the relay, so it never sees a deletion made on
// the relay's own store; the relay's moderation tells it with an Eviction instead.
type Evicter interface {
	// Evict drops, at once, everything e names that the service keeps, and serves none of it again. It returns e's
	// refusals, and drops nothing, for an eviction Validate refuses; and an error when it can't drop all of it, as
	// when ctx ends first; then the caller evicts again, which is safe: evicting what the service doesn't keep, or
	// dropped before, is no error.
	Evict(ctx context.Context, e Eviction) error
}

// Eviction names what a relay service drops: events by ID, every version of the events at an address, every event
// by a key, and blobs by hash. Its JSON gives each list under its own key, and leaves out an empty one.
type Eviction struct {
	// IDs names events by their IDs, each as 64 lowercase hex digits.
	IDs []string `json:"ids,omitempty"`
	// Addresses names every version of replaceable or addressable events, each as "kind:pubkey:d".
	Addresses []string `json:"addresses,omitempty"`
	// Keys names every event by each of these public keys, as 64 lowercase hex digits.
	Keys []string `json:"keys,omitempty"`
	// Hashes names blobs by the SHA-256 of their bytes, as 64 lowercase hex digits: the service drops what it keeps
	// of each, such as a copy or a preview.
	Hashes []string `json:"hashes,omitempty"`
}

// Validate returns the eviction's refusals as a strict.Errors, each at the JSON path its value takes, or nil when
// there are none: nostr.NoValue, at $, for an eviction that names nothing; nostr.NotLowercaseHex for an ID, a key or
// a hash that isn't 64 lowercase hex digits; and nostr.NotAnAddress or nostr.NotAddressable for an address
// nostr.ParseAddress refuses.
func (e Eviction) Validate() error {
	var refusals strict.Collector
	if len(e.IDs)+len(e.Addresses)+len(e.Keys)+len(e.Hashes) == 0 {
		refusals.Refuse("$", nostr.NoValue)
	}
	lists := []struct {
		key    string
		refers RefType
		values []string
	}{{"ids", RefEvent, e.IDs}, {"addresses", RefAddress, e.Addresses}, {"keys", RefKey, e.Keys},
		{"hashes", RefBlob, e.Hashes}}
	for _, list := range lists {
		for index, value := range list.values {
			if refusals.IsFull() {
				return refusals.Err()
			}
			if _, problem := (Ref{Type: list.refers, Value: value}).refusal(); problem != "" {
				refusals.Refuse("$."+list.key+"["+strconv.Itoa(index)+"]", problem)
			}
		}
	}
	return refusals.Err()
}

// BlobRemover takes a blob server's blobs out of service, on its relay's moderation's orders: for good, or until a
// moderator decides.
type BlobRemover interface {
	// DeleteBlob deletes the blob whose SHA-256 is hash, at once, whoever owns it, so the server never serves it
	// again. It returns nostr.NotLowercaseHex for a hash that isn't 64 lowercase hex digits; and an error when it
	// can't delete the blob, as when ctx ends first; then the caller deletes it again, which is safe: deleting a blob
	// the server doesn't hold, or deleted before, is no error.
	DeleteBlob(ctx context.Context, hash string) error
	// Quarantine stops serving the blob whose SHA-256 is hash, to anyone, and keeps its bytes for a moderator to
	// look at. It returns nostr.NotLowercaseHex for a hash that isn't 64 lowercase hex digits; and an error when it
	// can't, as when ctx ends first; then the caller quarantines it again, which is safe: quarantining a blob the
	// server doesn't hold, or quarantined before, is no error.
	Quarantine(ctx context.Context, hash string) error
}

// Reconciler checks what a relay service keeps against the relay's store, now and then, so a deletion made on the
// store itself, which a service that follows the relay never sees, reaches it in the end, even when no Eviction did.
type Reconciler interface {
	// Reconcile checks every event the service keeps against the relay's store, by ID, and drops those the store no
	// longer holds. It returns once it's done, or an error, as when the store can't be read or ctx ends first; then
	// the caller reconciles again later.
	Reconcile(ctx context.Context) error
}

// HealthReporter tells whatever watches a relay service, such as a monitor, how the service is doing.
type HealthReporter interface {
	// Health returns the service's health, or an error when it can't tell, as when ctx ends first.
	Health(ctx context.Context) (Health, error)
}

// Health is how a relay service is doing, as it reports it. Its JSON gives Ready under "ready", and State under
// "state" unless it's empty.
type Health struct {
	// Ready reports whether the service does its work now: false while it starts, rebuilds what it keeps, or has lost
	// what it reads from.
	Ready bool `json:"ready"`
	// State names what the service is doing, such as "live" or "rebuilding", written as a reason's rule is
	// (nostr.Reason): lowercase letters, digits, "." and "-"; empty for nothing more to say.
	State string `json:"state,omitempty"`
}

// Validate returns BadName for a State that isn't empty and isn't a name, or else nil.
func (h Health) Validate() error {
	if h.State != "" && !isReference(h.State, "") {
		return BadName
	}
	return nil
}
