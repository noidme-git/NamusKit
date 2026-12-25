package facts

import (
	"iter"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// state is what the store keeps, as its journal's lines build it.
//
// Bound: Options.MaxFacts facts besides the held events, as bounded counts them, past which the store forgets those
// whose loss makes no rule looser (makeRoom), as TestAStorePastItsBoundForgetsTheKeysItFirstSawLongestAgo,
// TestMakingRoomForgetsEveryAddressThatHoldsNoSlotFirst and TestMakingRoomForgetsTheTalliesThatNeverLapseLast show;
// what it may not forget, an address that holds a slot or a tally that will lapse, the rules that write it bound.
// Options.MaxHeldBytes bytes of held events, past which the store is full (Store.Full) and its relay refuses the
// events its chain would hold, as TestTheStoreIsFullOnceItHoldsMaxHeldBytes shows; versions indexes the held events
// alone.
type state struct {
	seen      map[string]time.Time                             // when each key was first seen
	order     []string                                         // seen's keys, in the order the state first saw them
	addresses map[string]map[nostr.Address]policy.AddressFacts // what's kept of each address, by its key
	counted   int                                              // the addresses kept, every key's
	tallies   map[string]policy.Tally                          // the tallies rules keep, by name
	holds     map[string]hold                                  // the events held for review, by ID
	heldBytes int                                              // the bytes of the events held, each one's raw
	versions  map[nostr.Address][]string                       // the IDs of the versions of each address held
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
		tallies:   map[string]policy.Tally{},
		holds:     map[string]hold{},
		versions:  map[nostr.Address][]string{},
	}
}

// replaced is the ID of the version of in's address the state holds awaiting a decision, which in replaces, as a
// newer version or one held after it lapsed at now; empty when there's none. kept reports whether in is kept: it
// isn't when it's older than a version of its address the state holds, awaiting a decision or approved, that hasn't
// lapsed at now, since the relay would never serve it once that version is imported. A newer version is held beside an
// approved one, which waits for its import.
func (st *state) replaced(in policy.Input, now time.Time) (replaced string, kept bool) {
	a, has := in.Event.Address()
	if !has {
		return "", true
	}
	for _, id := range st.versions[a] {
		held := st.holds[id]
		switch {
		case !held.lapsedAt(now) && !newer(in.Event.ID, in.Event.CreatedAt, id, held.version):
			return "", false
		case !held.approved:
			replaced = id
		}
	}
	return replaced, true
}

// olderPending are the IDs of the versions of in's address the state holds awaiting a decision that in, which the
// chain accepted, is newer than: the relay serves in, so it would never serve them.
func (st *state) olderPending(in policy.Input) []string {
	a, has := in.Event.Address()
	if !has {
		return nil
	}
	var ids []string
	for _, id := range st.versions[a] {
		if held := st.holds[id]; !held.approved && newer(in.Event.ID, in.Event.CreatedAt, id, held.version) {
			ids = append(ids, id)
		}
	}
	return ids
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
// snapshot keeps their bytes; and the tallies that have lapsed at now, which count nothing any more, so the daily
// tallies of days gone by don't build up.
func (st *state) prune(now time.Time) {
	for id, held := range st.holds {
		if held.lapsedAt(now) {
			st.forget(id, held)
		}
	}
	for name, t := range st.tallies {
		if lapsed(t.Lapses, now) {
			delete(st.tallies, name)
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
		if _, known := st.seen[p.Key]; !known {
			st.order = append(st.order, p.Key)
		}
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
	if p := l.Tally; p != nil {
		st.tallies[p.Name] = p.tally()
	}
	if p := l.Held; p != nil {
		// A snapshot's line holds an approved event with its approval: it never awaits a decision.
		held := p.hold(l.Approved == p.ID)
		earlier, kept := st.holds[p.ID]
		if !kept && held.version != nil {
			st.versions[held.version.address] = append(st.versions[held.version.address], p.ID)
		}
		st.heldBytes += len(held.raw) - len(earlier.raw)
		st.holds[p.ID] = held
	}
	if held, found := st.holds[l.Approved]; found && l.Approved != "" && !held.approved {
		held.approved = true
		st.holds[l.Approved] = held
	}
	for _, id := range l.Forget {
		if held, found := st.holds[id]; found {
			st.forget(id, held)
		}
	}
}

// forget lets go of the held event by id, held: its bytes, and its place among its address's versions.
func (st *state) forget(id string, held hold) {
	delete(st.holds, id)
	st.heldBytes -= len(held.raw)
	st.unindex(id, held)
}

// unindex takes the held event by id out of its address's versions, if it has an address.
func (st *state) unindex(id string, held hold) {
	if held.version == nil {
		return
	}
	a := held.version.address
	if rest := slices.DeleteFunc(st.versions[a], func(other string) bool { return other == id }); len(rest) > 0 {
		st.versions[a] = rest
	} else {
		delete(st.versions, a)
	}
}

// size is how many lines a snapshot of the state takes: one for each fact.
func (st *state) size() int {
	return len(st.seen) + st.counted + len(st.tallies) + len(st.holds)
}

// bounded is how many of the state's facts Options.MaxFacts bounds: each key first seen, each address and each tally.
// The held events are bounded by their bytes instead.
func (st *state) bounded() int {
	return len(st.seen) + st.counted + len(st.tallies)
}

// makeRoom forgets facts until the state keeps target of those Options.MaxFacts bounds, or none is left that it may
// forget: first what has lapsed at now, as prune does, and every address that holds no slot at now; then the keys it
// first saw longest ago; and last the tallies that never lapse, in the order of their names. None of these makes a
// rule's answer looser: a version at an address it forgot starts a new item, as one at a new address does; a key it
// forgot looks new, as one it never saw does; and a rule keeps a tally that never lapses only where forgetting it
// makes the rule stricter (policy.FactsWriter.SetTally). It forgets no address that holds a slot, no tally that
// hasn't lapsed and no held event that hasn't.
func (st *state) makeRoom(now time.Time, target int) {
	st.prune(now)
	for key, kept := range st.addresses {
		for a, facts := range kept {
			if !holdsSlot(facts, now) {
				delete(kept, a)
				st.counted--
			}
		}
		if len(kept) == 0 {
			delete(st.addresses, key)
		}
	}
	if forget := min(max(st.bounded()-target, 0), len(st.order)); forget > 0 {
		for _, key := range st.order[:forget] {
			delete(st.seen, key)
		}
		st.order = slices.Clone(st.order[forget:]) // a copy, so the keys forgotten are let go
	}
	if st.bounded() <= target {
		return
	}
	var lasting []string
	for name, t := range st.tallies {
		if t.Lapses.IsZero() {
			lasting = append(lasting, name)
		}
	}
	slices.Sort(lasting)
	for _, name := range lasting[:min(st.bounded()-target, len(lasting))] {
		delete(st.tallies, name)
	}
}

// snapshot is a line for each fact the state keeps, which replayed build the state again: the keys first seen come in
// the order the state first saw them, so the state they build forgets them in that order too.
func (st *state) snapshot() iter.Seq[line] {
	return func(yield func(line) bool) {
		for _, key := range st.order {
			if !yield(line{Seen: &seenPart{Key: key, At: instantOf(st.seen[key])}}) {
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
		for name, t := range st.tallies {
			if !yield(line{Tally: tallyPartOf(name, t)}) {
				return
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
