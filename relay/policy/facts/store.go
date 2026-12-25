// Package facts keeps the facts a relay's write policy reads (policy.Facts) and records those its chain and rules write
// (policy.FactsWriter): when the relay first took an event by each key, what it keeps of each address, the tallies its
// rules keep, the events it holds for review, and the ban list in force, which the reader of the relay's ban file
// (package banfile) keeps current. A relay's write-policy plugin opens one Store as it starts and gives it to its
// chain:
//
//	banList, err := banfile.OpenReader(banPath, reload.Options{Now: clock.Now, Signals: banHangups, Log: log})
//	store, err := facts.Open(facts.Options{Dir: stateDir, Now: clock.Now, Bans: banList, Log: log})
//	decision := rules.Decide(in, store)
//	rules.Commit(in, decision, store)
//
// That process alone opens the store, as one program opens a journal at a time: a moderator's decisions (Approve and
// Reject) reach the store through it, never through a second Open of the same folder, whose lines the first store's
// next compaction would drop.
//
// The store answers from memory, and keeps each write in a journal (package journal) in its folder, the file
// JournalName: one line for each write, synced to the disk before the write returns, so the facts outlast the relay
// restarting its plugin, and a crash. Open replays the journal, so a store opened again gives the answers it gave
// before; a crash in the middle of a write leaves the line cut short, and Open drops it, so the store answers as of
// the write before.
//
// A write the disk refuses is still answered from memory, as the chain decided, and the journal is behind until a later
// write puts a snapshot of every fact in its place. The next write tries one; after a snapshot fails, the store tries
// again at the next write, then two writes on, then four, the wait doubling up to Options.Bound writes, and a snapshot
// that works ends the wait. So once the disk takes writes again, the journal soon catches up, and a disk that keeps
// refusing costs one snapshot for each Options.Bound writes, not one for each write. A moderator's decision tries a
// snapshot at once, since it has to be recorded to count; if that try comes before one is due and fails, it puts off
// no other. A journal that holds Options.Bound lines, and twice the lines a snapshot of the facts takes, is compacted
// to that snapshot, so it grows with the facts, not with the writes. A snapshot leaves out the tallies that have
// lapsed, as it does the held events, so the daily tallies of days gone by don't build up.
//
// It logs nothing but what it recovers from, through Options.Log, and never a key, an ID, an address or what an event
// holds.
//
// Level: organism.
package facts

import (
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// JournalName is the name of the store's journal in its folder.
const JournalName = "facts"

// DefaultBound is the bound of a store's journal when its options give none.
const DefaultBound = 10_000

// Options say where a store keeps its journal, and what it takes from the relay.
type Options struct {
	// Dir is the folder the store keeps its journal in. It must be there already.
	Dir string
	// Now is the store's clock, which its answers about what has lapsed are as of; nil means the system's.
	Now func() time.Time
	// Bound is how many lines the journal holds before it's compacted: once it holds Bound lines, and twice the
	// lines a snapshot of the facts takes, the snapshot replaces them. It's also the longest wait between tries of a
	// snapshot that fails: the store tries again at the next write, then two writes on, then four, the wait doubling
	// up to Bound writes. Zero means DefaultBound.
	Bound int
	// Files are where the journal is kept; nil means the system's (journal.SystemFiles).
	Files journal.Files
	// Bans is the reader of the relay's ban file, which keeps the ban list Bans gives current as the file changes;
	// nil for an empty list.
	Bans *banfile.Reader
	// Log takes a line for each thing the store recovers from; nil means none. A line gives counts and errors, never
	// a fact.
	Log func(line string)
}

// Store is a relay's facts, in memory, with a journal behind them. It satisfies policy.FactsWriter. Several goroutines
// may use it at once. Make one with Open.
type Store struct {
	now   func() time.Time
	log   func(line string)
	bans  func() *bans.List
	bound int

	lock    sync.Mutex
	journal *journal.Journal[line]
	state   state
	lines   int     // the lines the journal holds after its header
	behind  bool    // a write the journal couldn't take is in memory alone, until a snapshot replaces the journal
	backoff backoff // when the store next tries a snapshot, after one failed
}

// Open opens the store o describes, replaying its journal, or making one when there's none. It returns the journal's
// errors: one opening or reading its file, and journal.ErrDamaged for a line that isn't a fact.
func Open(o Options) (*Store, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.Bound <= 0 {
		o.Bound = DefaultBound
	}
	j, err := journal.Open[line](journal.Options{Dir: o.Dir, Name: JournalName, Files: o.Files, Log: o.Log})
	if err != nil {
		return nil, err
	}
	s := &Store{now: o.Now, log: o.Log, bans: banListOf(o.Bans), bound: o.Bound, journal: j, state: newState(),
		backoff: backoff{bound: o.Bound}}
	err = j.Replay(func(l line) error {
		s.state.apply(l)
		s.lines++
		return nil
	})
	if err != nil {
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

// Live counts key's addresses that hold a slot in category, which isn't empty: those no deletion, sale or takedown
// has freed, and that haven't lapsed at the store's now. An address lapses at its Expires, and frees its slot then,
// with no write.
func (s *Store) Live(key, category string) int {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	live := 0
	for _, kept := range s.state.addresses[key] {
		if category != "" && kept.Category == category && !kept.Freed && !lapsed(kept.Expires, now) {
			live++
		}
	}
	return live
}

// lapsed reports whether something that expires at expires has lapsed at now: it has an expiry, and now is at it or
// after it.
func lapsed(expires, now time.Time) bool {
	return !expires.IsZero() && !now.Before(expires)
}

// Tally is the tally kept by name, as a rule last set it, lapsed or not; the zero Tally when the store keeps none, as
// once a compaction forgot it after it lapsed.
func (s *Store) Tally(name string) policy.Tally {
	s.lock.Lock()
	defer s.lock.Unlock()
	return s.state.tallies[name]
}

// Address is what the relay keeps of a; false when it keeps nothing.
func (s *Store) Address(a nostr.Address) (policy.AddressFacts, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	kept, found := s.state.addresses[a.PubKey][a]
	return kept, found
}

// Held is the first reason of the event the relay holds for review by id: the answer its sender got, so a resent held
// event gets the same answer; false when it holds none, as once a moderator decided on it, or once it lapsed at its
// expiry (NIP-40) on the store's clock.
func (s *Store) Held(id string) (nostr.Reason, bool) {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	held, found := s.state.held(id, now)
	if !found || held.approved || len(held.reasons) == 0 {
		return nostr.Reason{}, false
	}
	return held.reasons[0], true
}

// HeldAt reports whether the store holds a version of a for review: one awaiting a moderator's decision, as Held gives
// it, or one a moderator approved, awaiting its import, as Approved reports it; none that has lapsed at its expiry on
// the store's clock.
func (s *Store) HeldAt(a nostr.Address) bool {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	return s.state.heldAt(a, now)
}

// Bans is the ban list in force, as the reader Options.Bans gave keeps it current from its file; an empty list when
// the options gave none.
func (s *Store) Bans() *bans.List {
	return s.bans()
}

// banListOf reads the ban list in force from reader, which keeps it current from its file; with no reader, it gives
// an empty list.
func banListOf(reader *banfile.Reader) func() *bans.List {
	if reader != nil {
		return reader.List
	}
	empty := bans.Parse(nil)
	return func() *bans.List { return empty }
}

// Accept records an event the chain accepted: its author as first seen at in.Now, unless it was seen before. An event
// a moderator approved is kept no longer: the approval did its work. Nor is a version of its address awaiting a
// decision that it's newer than, as NIP-01 orders them: the relay serves the newer one.
func (s *Store) Accept(in policy.Input) {
	s.lock.Lock()
	defer s.lock.Unlock()
	l := line{Seen: s.state.newlySeen(in), Forget: s.state.olderPending(in)}
	if held, found := s.state.holds[in.Event.ID]; found && held.approved {
		l.Forget = append(l.Forget, in.Event.ID)
	}
	s.commit(l)
}

// Hold keeps an event the chain holds for review, its exact bytes (in.Raw) with every hold's reason, in the chain's
// order, unless it holds an event by its ID already, or one a moderator approved; and records its author as first seen
// at in.Now, unless it was seen before. Of the versions of an address, as NIP-01 orders them, it keeps none older than
// one it holds, awaiting a decision or approved, unless that one has lapsed: a newer version replaces the one awaiting
// a decision, and is held beside an approved one, which waits for its import. A held event lapses at its expiry
// (NIP-40), on the store's clock. The store bounds neither how many events it holds nor their size: each one's bytes
// stay in memory, and in the journal, until a moderator decides on it or it lapses, so the chain's rules bound what
// they hold, as by refusing a key's events once enough of them await a decision.
func (s *Store) Hold(in policy.Input, reasons []nostr.Reason) {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	l := line{Seen: s.state.newlySeen(in)}
	if _, found := s.state.holds[in.Event.ID]; !found {
		if replaced, kept := s.state.replaced(in, now); kept {
			l.Held = heldPartOf(in.Event.ID, holdOf(in, reasons))
			if replaced != "" {
				l.Forget = []string{replaced}
			}
		}
	}
	s.commit(l)
}

// SetAddress records what the relay keeps of a, in place of what it kept.
func (s *Store) SetAddress(a nostr.Address, kept policy.AddressFacts) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.commit(line{Address: addressPartOf(a, kept)})
}

// SetTally records t, the tally a rule keeps by name, in place of what was kept.
func (s *Store) SetTally(name string, t policy.Tally) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.commit(line{Tally: tallyPartOf(name, t)})
}
