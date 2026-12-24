package facts

import (
	"iter"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// state is what the store keeps, as its journal's lines build it.
type state struct {
	seen      map[string]time.Time                             // when each key was first seen
	addresses map[string]map[nostr.Address]policy.AddressFacts // what's kept of each address, by its key
	counted   int                                              // the addresses kept, every key's
	holds     map[string]hold                                  // the events held for review, by ID
}

// hold is an event held for review: when the relay took it, its exact bytes, every hold's reason, and whether a
// moderator approved it.
type hold struct {
	at       time.Time
	raw      []byte
	reasons  []nostr.Reason
	approved bool
}

// newState is a state that keeps nothing.
func newState() state {
	return state{
		seen:      map[string]time.Time{},
		addresses: map[string]map[nostr.Address]policy.AddressFacts{},
		holds:     map[string]hold{},
	}
}

// newlySeen is the part that records in's author as first seen at in.Now; nil when the author was seen before.
func (st *state) newlySeen(in policy.Input) *seenPart {
	if _, seen := st.seen[in.Event.PubKey]; seen {
		return nil
	}
	return &seenPart{Key: in.Event.PubKey, At: instantOf(in.Now)}
}

// apply puts what l records in place, as the store does when it writes l and when it replays it.
func (st *state) apply(l line) {
	if p := l.Seen; p != nil {
		st.seen[p.Key] = p.At.time()
	}
	if p := l.Address; p != nil {
		a := p.address()
		if st.addresses[a.PubKey] == nil {
			st.addresses[a.PubKey] = map[nostr.Address]policy.AddressFacts{}
		}
		if _, kept := st.addresses[a.PubKey][a]; !kept {
			st.counted++
		}
		st.addresses[a.PubKey][a] = p.facts()
	}
	if p := l.Held; p != nil {
		st.holds[p.ID] = hold{at: p.At.time(), raw: p.Raw, reasons: p.reasons()}
	}
	if held, found := st.holds[l.Approved]; found && l.Approved != "" {
		held.approved = true
		st.holds[l.Approved] = held
	}
	if l.Forget != "" {
		delete(st.holds, l.Forget)
	}
}

// size is how many lines a snapshot of the state takes: one for each fact.
func (st *state) size() int {
	return len(st.seen) + st.counted + len(st.holds)
}

// snapshot is a line for each fact the state keeps, which replayed in any order build the state again.
func (st *state) snapshot() iter.Seq[line] {
	return func(yield func(line) bool) {
		for key, at := range st.seen {
			if !yield(line{Seen: &seenPart{Key: key, At: instantOf(at)}}) {
				return
			}
		}
		for _, kept := range st.addresses {
			for a, facts := range kept {
				if !yield(line{Address: addressPartOf(a, facts)}) {
					return
				}
			}
		}
		for id, held := range st.holds {
			l := line{Held: &heldPart{ID: id, At: instantOf(held.at), Raw: held.raw, Reasons: reasonParts(held.reasons)}}
			if held.approved {
				l.Approved = id
			}
			if !yield(l) {
				return
			}
		}
	}
}
