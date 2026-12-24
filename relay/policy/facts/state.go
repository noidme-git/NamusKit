package facts

import (
	"iter"
	"slices"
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
	heldAt    map[nostr.Address]string                         // the ID of the version of each address held
}

// hold is an event held for review: when the relay took it, its exact bytes, every hold's reason, when it lapses,
// which version of its address it is, if it has one, and whether a moderator approved it.
type hold struct {
	at       time.Time
	raw      []byte
	reasons  []nostr.Reason
	expires  time.Time // the zero Time for an event that doesn't lapse
	version  *version
	approved bool
}

// lapsedAt reports whether the held event has lapsed at now, at its expiry (NIP-40): from then on the relay wouldn't
// serve it, so the store holds it no longer.
func (h hold) lapsedAt(now time.Time) bool {
	return lapsed(h.expires, now)
}

// version is which version of an address an event is: the address, and when the event was made.
type version struct {
	address nostr.Address
	created int64
}

// holdOf is in held for reasons: a copy of its bytes and its reasons, held at in.Now, lapsing at its expiry. An
// expiration tag that doesn't read (nostr.BadExpiration) gives none.
func holdOf(in policy.Input, reasons []nostr.Reason) hold {
	held := hold{at: in.Now, raw: slices.Clone(in.Raw), reasons: slices.Clone(reasons)}
	if seconds, has, _ := in.Event.Expiration(); has {
		held.expires = time.Unix(seconds, 0).UTC()
	}
	if a, has := in.Event.Address(); has {
		held.version = &version{address: a, created: in.Event.CreatedAt}
	}
	return held
}

// newer reports whether the event by id, made at created, is a newer version of its address than other's, the event
// by otherID: made later, or in the same second with the lower ID, as NIP-01 orders versions.
func newer(id string, created int64, otherID string, other *version) bool {
	return created > other.created || created == other.created && id < otherID
}

// newState is a state that keeps nothing.
func newState() state {
	return state{
		seen:      map[string]time.Time{},
		addresses: map[string]map[nostr.Address]policy.AddressFacts{},
		holds:     map[string]hold{},
		heldAt:    map[nostr.Address]string{},
	}
}

// replaced is the ID of the version of in's address the state holds, awaiting a decision, which in replaces, as a
// newer version or one held after it lapsed at now; empty when there's none. kept reports whether in is kept: it
// isn't when it's older than a version that hasn't lapsed.
func (st *state) replaced(in policy.Input, now time.Time) (id string, kept bool) {
	a, has := in.Event.Address()
	if !has {
		return "", true
	}
	id, found := st.heldAt[a]
	if !found {
		return "", true
	}
	held := st.holds[id]
	if !held.lapsedAt(now) && !newer(in.Event.ID, in.Event.CreatedAt, id, held.version) {
		return "", false
	}
	return id, true
}

// held is the event the state holds by id at now; false when it holds none, or the one it holds has lapsed at now.
func (st *state) held(id string, now time.Time) (hold, bool) {
	held, found := st.holds[id]
	if !found || id == "" || held.lapsedAt(now) {
		return hold{}, false
	}
	return held, true
}

// prune forgets the held events that have lapsed at now, which no answer gives any more, so neither memory nor a
// snapshot keeps their bytes.
func (st *state) prune(now time.Time) {
	for id, held := range st.holds {
		if held.lapsedAt(now) {
			delete(st.holds, id)
			st.unindex(id, held)
		}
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
		// A snapshot's line holds an approved event with its approval: it never awaits a decision.
		held := p.hold(l.Approved == p.ID)
		st.holds[p.ID] = held
		if held.version != nil && !held.approved {
			st.heldAt[held.version.address] = p.ID
		}
	}
	if held, found := st.holds[l.Approved]; found && l.Approved != "" && !held.approved {
		held.approved = true
		st.holds[l.Approved] = held
		st.unindex(l.Approved, held)
	}
	if held, found := st.holds[l.Forget]; found && l.Forget != "" {
		delete(st.holds, l.Forget)
		st.unindex(l.Forget, held)
	}
}

// unindex takes the held event by id out of the index of the versions awaiting a decision, if it's there.
func (st *state) unindex(id string, held hold) {
	if held.version != nil && st.heldAt[held.version.address] == id {
		delete(st.heldAt, held.version.address)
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
			l := line{Held: heldPartOf(id, held)}
			if held.approved {
				l.Approved = id
			}
			if !yield(l) {
				return
			}
		}
	}
}
