package render

import (
	"iter"
	"slices"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// strfry's own numbers, which strfry.conf keeps where the instance's profiles give none.
const (
	strfryEventBytes         = 65536    // the largest event, as JSON
	strfryOlderThan          = 94608000 // how old a stored kind's event may be, in seconds: three years
	strfryNewerThan          = 900      // how far ahead any event may be dated, in seconds
	strfryEphemeralOlderThan = 60       // how old an ephemeral kind's event may be, in seconds
	strfryTags               = 2000     // the most tags an event may have
	strfryTagValueBytes      = 1024     // the largest tag value
	strfryMessageBytes       = 131072   // the largest message a client may send
	strfryFiltersPerRequest  = 200      // the most filters a request may hold
	strfryMaxLimit           = 500      // the most stored events a filter is served
	strfrySubscriptions      = 20       // the most subscriptions a connection may hold
)

// largestKind is the largest kind there is: NIP-01's kinds run from 0 to 65,535.
const largestKind nostr.Kind = 65535

// readCaps are the caps strfry keeps on a read.
type readCaps struct {
	maxLimit, subscriptions, filters int
}

// readCapsOf are the caps strfry keeps on a read: the gate budget's, so the relay serves what the gate lets through
// and a filter no more events than its budget's MaxLimit, as NIP-11's max_limit says; and strfry's own where the
// budget leaves one off, or the instance runs no gate.
func readCapsOf(gateBudget budget.Limits) readCaps {
	return readCaps{
		maxLimit:      orOwn(gateBudget.MaxLimit, strfryMaxLimit),
		subscriptions: orOwn(gateBudget.SubscriptionsPerConnection, strfrySubscriptions),
		filters:       orOwn(gateBudget.FiltersPerRequest, strfryFiltersPerRequest),
	}
}

// orOwn is a budget's cap, or strfry's own when the budget leaves it off, at zero.
func orOwn(budgets, own int) int {
	if budgets > 0 {
		return budgets
	}
	return own
}

// eventLimits are the bounds strfry keeps on an event: each so it refuses no event its write policy takes. oldest is
// how old an event of any kind the policy takes may be: the looser of the two bounds on age, of the classes it takes
// kinds of.
type eventLimits struct {
	eventBytes, tags, tagValueBytes, messageBytes int64
	olderThan, ephemeralOlderThan, newerThan      int64
	oldest                                        int64
}

// eventLimitsOf are the bounds strfry keeps on an event under the write policy p. strfry dates an ephemeral kind's
// event by its own bound, and every other kind's by another, so each is fenced by the kinds of its class the policy
// takes; how far ahead an event is dated, by all of them. A message may hold twice the largest event, as strfry's own
// sizes have it, and never less than strfry's own.
func eventLimitsOf(p policyLimits) eventLimits {
	stored, ephemeral := boundOf(p.past, p.taken, isStored), boundOf(p.past, p.taken, isEphemeral)
	limits := eventLimits{
		eventBytes:         boundOf(p.bytes, p.taken, anyKind).fence(strfryEventBytes),
		tags:               boundOf(p.tags, p.taken, anyKind).fence(strfryTags),
		tagValueBytes:      boundOf(p.tagValue, p.taken, anyKind).fence(strfryTagValueBytes),
		olderThan:          stored.fence(strfryOlderThan),
		ephemeralOlderThan: ephemeral.fence(strfryEphemeralOlderThan),
		newerThan:          boundOf(p.ahead, p.taken, anyKind).fence(strfryNewerThan),
	}
	limits.messageBytes = max(strfryMessageBytes, 2*limits.eventBytes)
	if stored.taken {
		limits.oldest = limits.olderThan
	}
	if ephemeral.taken {
		limits.oldest = max(limits.oldest, limits.ephemeralOlderThan)
	}
	return limits
}

// The classes of kinds strfry bounds apart.
func anyKind(nostr.Kind) bool       { return true }
func isStored(k nostr.Kind) bool    { return k.Class() != nostr.Ephemeral }
func isEphemeral(k nostr.Kind) bool { return k.Class() == nostr.Ephemeral }

// kindSet is the kinds a write policy takes: every kind, until a kinds rule lists those it accepts, and then those
// every such rule accepts.
type kindSet struct {
	every  bool
	listed []nostr.Kind // in order, each once; when not every
}

// everyKind is the set of every kind.
func everyKind() kindSet {
	return kindSet{every: true}
}

// only is the kinds of s that accept lists too.
func (s kindSet) only(accept []nostr.Kind) kindSet {
	var kept kindSet
	for _, kind := range accept {
		if (s.every || slices.Contains(s.listed, kind)) && !slices.Contains(kept.listed, kind) {
			kept.listed = append(kept.listed, kind)
		}
	}
	slices.Sort(kept.listed)
	return kept
}

// all yields each kind of s, in order.
func (s kindSet) all() iter.Seq[nostr.Kind] {
	if !s.every {
		return slices.Values(s.listed)
	}
	return func(yield func(nostr.Kind) bool) {
		for kind := nostr.Kind(0); kind <= largestKind; kind++ {
			if !yield(kind) {
				return
			}
		}
	}
}

// bound is what one limit's bounds say of a class of the kinds a policy takes: the loosest bound of those that have
// one, whether some of them have one, whether every one does, and whether the policy takes any kind of the class.
type bound struct {
	loosest            int64
	some, every, taken bool
}

// boundOf is what bounds say of the kinds of taken in the class inClass keeps. A class the policy takes no kind of
// is bounded by none.
func boundOf(bounds perKind, taken kindSet, inClass func(nostr.Kind) bool) bound {
	b, classTaken := bound{every: true}, false
	for kind := range taken.all() {
		if !inClass(kind) {
			continue
		}
		classTaken = true
		value, has := bounds[kind]
		if !has {
			b.every = false
			continue
		}
		if !b.some || value > b.loosest {
			b.loosest = value
		}
		b.some = true
	}
	b.every, b.taken = b.every && classTaken, classTaken
	return b
}

// fence is the bound strfry keeps for the class, given its own: the loosest the kinds have when every one has one,
// so strfry refuses none the policy takes; and otherwise strfry's own, or the loosest the bounded kinds have where it's
// looser, so strfry refuses none the policy takes within a bound it gives.
func (b bound) fence(own int64) int64 {
	switch {
	case b.every:
		return b.loosest
	case b.some:
		return max(own, b.loosest)
	}
	return own
}

// published is the bound a relay publishes for the class, and whether it publishes one: the loosest, when every kind
// has one, as no event of any kind it takes passes it.
func (b bound) published() (int64, bool) {
	return b.loosest, b.every
}
