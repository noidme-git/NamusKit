package index

import (
	"maps"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
)

// Eviction names documents an Index drops for good, whoever made them, as a takedown asks: a relay's moderation names
// them, as the entries of its ban list do. It has no date and no end, so it isn't a request to vanish (NIP-62), which
// ends only the events its key made before it, nor a ban that lapses or is lifted: see Evict.
type Eviction struct {
	// IDs names events by their IDs, each as 64 lowercase hex digits.
	IDs []string
	// Addresses names every version of the events at each address.
	Addresses []nostr.Address
	// Keys names every event by each public key, as 64 lowercase hex digits.
	Keys []string
}

// evictions is what the evictions an index was given named, which it never takes again.
type evictions struct {
	ids       map[string]struct{}
	addresses map[nostr.Address]struct{}
	keys      map[string]struct{}
}

// newEvictions gives evictions that name nothing.
func newEvictions() evictions {
	return evictions{ids: map[string]struct{}{}, addresses: map[nostr.Address]struct{}{}, keys: map[string]struct{}{}}
}

// Evict drops what eviction names at once, and keeps it out for good: a document it names that comes later, at any
// version and made at any time, isn't taken. Naming what the index doesn't hold, or dropped before, keeps that out
// and changes nothing else. Nothing but a new index undoes an eviction: what a ban that lapses or is lifted lets back
// in, or an event held for review that a moderator lets through, the index takes only once it's rebuilt. It keeps
// what evictions name beside its tombstones, outside its Limits: as many as the relay's moderation names.
func (x *Index) Evict(eviction Eviction) {
	x.lock.Lock()
	defer x.lock.Unlock()
	x.sweep(x.now())
	for _, eventID := range eviction.IDs {
		x.evicted.ids[eventID] = struct{}{}
	}
	for _, address := range eviction.Addresses {
		x.evicted.addresses[address] = struct{}{}
	}
	for _, key := range eviction.Keys {
		x.evicted.keys[key] = struct{}{}
	}
	for _, e := range slices.Clone(x.all) {
		if x.evicted.name(e.doc) {
			x.leave(e)
		}
	}
}

// Evictions gives what the evictions the index was given named, each once, each list in order: what a program gives a
// new index it rebuilds this one into, for other settings, so what an eviction named stays out across the rebuild, as
// for the index's life.
func (x *Index) Evictions() Eviction {
	x.lock.Lock()
	defer x.lock.Unlock()
	return Eviction{
		IDs: slices.Sorted(maps.Keys(x.evicted.ids)),
		Addresses: slices.SortedFunc(maps.Keys(x.evicted.addresses), func(a, b nostr.Address) int {
			return strings.Compare(a.String(), b.String())
		}),
		Keys: slices.Sorted(maps.Keys(x.evicted.keys)),
	}
}

// name reports whether an eviction named d: its event, its address or its author.
func (v evictions) name(d doc.Doc) bool {
	_, byID := v.ids[d.ID]
	_, atAddress := v.addresses[d.Address]
	_, byKey := v.keys[d.Address.PubKey]
	return byID || atAddress || byKey
}
