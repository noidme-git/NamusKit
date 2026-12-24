// Package facts keeps the facts a relay's write policy reads (policy.Facts) and records those its chain and rules write
// (policy.FactsWriter): when the relay first took an event by each key, what it keeps of each address, the events it
// holds for review, and the ban list in force. A relay's write-policy plugin opens one Store as it starts and gives it
// to its chain:
//
//	store, err := facts.Open(facts.Options{Dir: stateDir, Now: clock.Now, Log: log})
//	decision := rules.Decide(in, store)
//	rules.Commit(in, decision, store)
//
// The store answers from memory, and keeps each write in a journal (package journal) in its folder: one line for each
// write, synced to the disk before the write returns, so the facts outlast the relay restarting its plugin, and a
// crash. Open replays the journal, so a store opened again gives the answers it gave before.
//
// It logs nothing but what it recovers from, through Options.Log, and never a key, an ID, an address or what an event
// holds.
//
// Level: organism.
package facts

import (
	"fmt"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// journalName is the journal's file name in the store's folder.
const journalName = "facts"

// Options say where a store keeps its journal, and what it takes from the relay.
type Options struct {
	// Dir is the folder the store keeps its journal in. It must be there already.
	Dir string
	// Now is the store's clock, which its answers about what has lapsed are as of; nil means the system's.
	Now func() time.Time
	// Log takes a line for each thing the store recovers from; nil means none. A line gives counts and errors, never
	// a fact.
	Log func(line string)
}

// Store is a relay's facts, in memory, with a journal behind them. It satisfies policy.FactsWriter. Several goroutines
// may use it at once. Make one with Open.
type Store struct {
	now  func() time.Time
	log  func(line string)
	bans *bans.List

	lock    sync.Mutex
	journal *journal.Journal[line]
	state   state
}

// state is what the store keeps, as its journal's lines build it.
type state struct {
	seen      map[string]time.Time                             // when each key was first seen
	addresses map[string]map[nostr.Address]policy.AddressFacts // what's kept of each address, by its key
	holds     map[string]hold                                  // the events held for review, by ID
}

// hold is an event held for review: when the relay took it, its exact bytes, and every hold's reason.
type hold struct {
	at      time.Time
	raw     []byte
	reasons []nostr.Reason
}

// Open opens the store o describes, replaying its journal, or making one when there's none. It returns the journal's
// errors: one opening or reading its file, and journal.ErrDamaged for a line that isn't a fact.
func Open(o Options) (*Store, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	j, err := journal.Open[line](journal.Options{Dir: o.Dir, Name: journalName, Log: o.Log})
	if err != nil {
		return nil, err
	}
	s := &Store{now: o.Now, log: o.Log, bans: bans.Parse(nil), journal: j, state: state{
		seen:      map[string]time.Time{},
		addresses: map[string]map[nostr.Address]policy.AddressFacts{},
		holds:     map[string]hold{},
	}}
	if err := j.Replay(func(l line) error { s.state.apply(l); return nil }); err != nil {
		j.Close()
		return nil, err
	}
	return s, nil
}

// Close closes the store's journal. The store records nothing after it.
func (s *Store) Close() error {
	return s.journal.Close()
}

// FirstSeen is when the relay first took an event by key, accepting it or holding it; false when it never has.
func (s *Store) FirstSeen(key string) (time.Time, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	at, seen := s.state.seen[key]
	return at, seen
}

// Live counts key's addresses that hold a slot in category, which isn't empty, and that no deletion, sale or
// takedown has freed.
func (s *Store) Live(key, category string) int {
	s.lock.Lock()
	defer s.lock.Unlock()
	live := 0
	for _, kept := range s.state.addresses[key] {
		if category != "" && kept.Category == category && !kept.Freed {
			live++
		}
	}
	return live
}

// Address is what the relay keeps of a; false when it keeps nothing.
func (s *Store) Address(a nostr.Address) (policy.AddressFacts, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	kept, found := s.state.addresses[a.PubKey][a]
	return kept, found
}

// Held is the first reason of the event the relay holds for review by id: the answer its sender got, so a resent held
// event gets the same answer; false when it holds none.
func (s *Store) Held(id string) (nostr.Reason, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	held, found := s.state.holds[id]
	if !found || len(held.reasons) == 0 {
		return nostr.Reason{}, false
	}
	return held.reasons[0], true
}

// Bans is the ban list in force: an empty one.
func (s *Store) Bans() *bans.List {
	return s.bans
}

// Accept records an event the chain accepted: its author as first seen at in.Now, unless it was seen before.
func (s *Store) Accept(in policy.Input) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.write(line{Seen: s.state.newlySeen(in)})
}

// Hold keeps an event the chain holds for review, with every hold's reason, in the chain's order, unless it holds an
// event by its ID already; and records its author as first seen at in.Now, unless it was seen before.
func (s *Store) Hold(in policy.Input, reasons []nostr.Reason) {
	s.lock.Lock()
	defer s.lock.Unlock()
	l := line{Seen: s.state.newlySeen(in)}
	if _, found := s.state.holds[in.Event.ID]; !found {
		l.Held = &heldPart{ID: in.Event.ID, At: instantOf(in.Now), Raw: slices.Clone(in.Raw),
			Reasons: reasonParts(reasons)}
	}
	s.write(l)
}

// SetAddress records what the relay keeps of a, in place of what it kept.
func (s *Store) SetAddress(a nostr.Address, kept policy.AddressFacts) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.write(line{Address: addressPartOf(a, kept)})
}

// write records l, unless it holds no part, in the journal, then in memory. A line the journal couldn't take is
// logged, and kept in memory still, so the store answers as the chain decided. The caller holds the lock.
func (s *Store) write(l line) {
	if l == (line{}) {
		return
	}
	if err := s.journal.Append(l); err != nil {
		s.logf("facts: a write couldn't be recorded: %v", err)
	}
	s.state.apply(l)
}

// logf writes a line to the store's log, when it has one.
func (s *Store) logf(format string, values ...any) {
	if s.log != nil {
		s.log(fmt.Sprintf(format, values...))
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
		st.addresses[a.PubKey][a] = p.facts()
	}
	if p := l.Held; p != nil {
		st.holds[p.ID] = hold{at: p.At.time(), raw: p.Raw, reasons: p.reasons()}
	}
}
