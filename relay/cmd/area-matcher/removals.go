package main

import (
	"context"
	"sync"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/removals"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// The outcomes the removals count.
const (
	countDeletions = "deletions.read"
	countRemoved   = "listings.removed"
	countEvictions = "evictions"
)

// removalCountNames are the names of the outcomes the removals count.
func removalCountNames() []string {
	return []string{countDeletions, countRemoved, countEvictions}
}

// listingRemovals keeps removed listings out of the alerts: it remembers each removal (package removals), a request to
// delete listings that their author publishes, which the follower reads beside them, or an eviction the relay's
// moderation sends through the control socket; drops what each removes from the alerts waiting, at once; and keeps
// out a version of a listing one removed that comes later. It holds its memory and the alerts' counts together, under
// one lock, so once Evict returns no alert counts what it named. Several goroutines may use it at once.
type listingRemovals struct {
	lock   sync.Mutex
	memory *removals.Memory
	alerts alerts
	count  func(name string, n int)
}

// newListingRemovals makes the removals of the listings, which remember them in memory, drop what each removes from
// alerts, and count with count.
func newListingRemovals(memory *removals.Memory, alerts alerts, count func(name string, n int)) *listingRemovals {
	return &listingRemovals{memory: memory, alerts: alerts, count: count}
}

// delete takes request, a request to delete events (NIP-09) that the follower read: what it removes of its author's
// own listings is dropped from the alerts, and kept out.
func (r *listingRemovals) delete(request nostr.Event) {
	r.lock.Lock()
	defer r.lock.Unlock()
	r.count(countDeletions, 1)
	if removal, err := r.memory.Delete(request); err == nil {
		r.alerts.removed(dropping(removal))
	}
}

// Evict drops what e names from the alerts waiting, whoever made it, and keeps every version of it out from then on,
// as contract.Evicter says: a matcher's counts are what it keeps. It returns e's refusals, and drops nothing, for an
// eviction contract's Validate refuses. It works in memory, so it never fails otherwise, and doesn't wait on ctx.
func (r *listingRemovals) Evict(_ context.Context, e contract.Eviction) error {
	r.lock.Lock()
	defer r.lock.Unlock()
	removal, err := r.memory.Evict(e)
	if err != nil {
		return err
	}
	r.count(countEvictions, 1)
	r.alerts.removed(dropping(removal))
	return nil
}

// admit runs match for event, a listing's version, unless a removal the memory remembers removes it, which it counts.
// match runs under the lock, so no removal comes between the memory's word and the alerts' counts.
func (r *listingRemovals) admit(event nostr.Event, match func()) {
	r.lock.Lock()
	defer r.lock.Unlock()
	if r.memory.Removes(removals.VersionOf(event)) {
		r.count(countRemoved, 1)
		return
	}
	match()
}

// dropping is what removal removes, as a watch's throttle takes it: a listing's address and its version counted.
func dropping(removal removals.Removal) func(listing nostr.Address, v watch.Version) bool {
	return func(listing nostr.Address, v watch.Version) bool {
		return removal.Removes(removals.Version{Address: listing, Author: listing.PubKey, ID: v.ID,
			CreatedAt: v.CreatedAt.Unix()})
	}
}
