// Package watchstore keeps a matcher's watches (package watch), each under its key, so they outlast a restart: in a
// journal (package journal), which the store replays as it opens, then appends a line to for each watch put, alerted
// or deleted.
//
// A watch is kept under its key (watch.Key): its owner, the key that signed the request that put it, and its ID. A
// request reaches only the watches of the key that signs it: another key's delete of an ID finds no watch of its own,
// and its put of the ID keeps a watch of its own beside the owner's, so it can neither replace nor delete the owner's
// watch, nor tell that it's there.
//
// A watch is kept whole, as it was put: its pass is bytes sealed for the push relay, which the store keeps as they are
// and never reads. It ends at its Expires, on the matcher's clock: from then the store has no watch under its key, and
// Expire drops it, needing no line, as the store skips a watch that has ended when it replays its journal.
//
// Beside each watch it keeps the watch's pace (watch.Pace), so the matcher's throttle carries on as it was when the
// matcher starts again: when the watch's search was put, and when its last alert was sent, which Alerted records. A
// watch put again with the same search (watch.Search), as when its device renews it with another pass or end, keeps
// its pace; a new one, one put again with another search, and one put in place of one that has ended start afresh,
// counting from when they were put, with no alert. A watch's line holds its pace, so the store never keeps one
// without the other.
//
// It keeps at most its Limits' watches: so many for one owner, and so many in all, which keys made at will could
// otherwise fill. A watch that has ended keeps its place until Expire drops it, so what the store holds stays within
// them; a matcher calls Expire now and then, such as each minute.
//
// The journal stays about as long as the watches kept: once it holds more than twice their lines, and some, the store
// compacts it to a line for each watch that hasn't ended. A watch deleted or ended leaves the folder sooner, within
// one Expire: Expire, and Close, compact the journal whenever it holds a watch the store no longer keeps, whether that
// watch went since the last compaction or the store found it gone as it opened.
//
// Matching finds the watches a listing matches through an index of the watches by cell, so it reads only those of
// the cells of the listing's place, and watch.Match decides each.
//
// It keeps watches and their paces only, and nothing of the listings it matches: neither the store nor its folder
// holds a listing's text, place, price, photos or address. What it logs, through Options.Log, names its journal and
// gives counts, never a watch's owner, ID, values or pass.
//
// Level: organism.
package watchstore

import (
	"bytes"
	"cmp"
	"fmt"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// Error is a refusal of the store's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrNotFound is a key with no watch under it: one never put, deleted or ended, or another key's.
	ErrNotFound Error = "watchstore: no watch under the key"
	// ErrTooMany is a new watch of an owner that keeps as many as the limits let one owner keep.
	ErrTooMany Error = "watchstore: the owner keeps as many watches as it may"
	// ErrFull is a new watch when the store keeps as many as the limits let it keep.
	ErrFull Error = "watchstore: the store keeps as many watches as it may"
	// ErrLimits is limits Check refuses.
	ErrLimits Error = "watchstore: limits refused"
)

// Limits are how many watches a store keeps. DefaultLimits gives neutral ones.
type Limits struct {
	// MaxPerOwner is the most watches one owner keeps.
	MaxPerOwner int
	// MaxWatches is the most watches the store keeps, of every owner.
	MaxWatches int
}

// DefaultLimits are neutral limits: 32 watches for one owner, and 10,000 in all.
func DefaultLimits() Limits {
	return Limits{MaxPerOwner: 32, MaxWatches: 10_000}
}

// Check refuses, with ErrLimits, a MaxPerOwner or a MaxWatches below 1.
func (l Limits) Check() error {
	if l.MaxPerOwner < 1 || l.MaxWatches < 1 {
		return ErrLimits
	}
	return nil
}

// Options say where a store is kept, and what it takes from the matcher.
type Options struct {
	// Dir is the folder the store's journal is in, which the matcher owns. It must be there already.
	Dir string
	// Name is the journal's file name in Dir.
	Name string
	// Limits are how many watches the store keeps.
	Limits Limits
	// Now is the matcher's clock; nil means the computer's.
	Now func() time.Time
	// Files are where the journal is kept; nil means the system's.
	Files journal.Files
	// Log takes a line for each thing the store and its journal recover from, such as a compaction that failed, which
	// names the journal and counts, never a watch; nil means none.
	Log func(line string)
}

// Store is a matcher's watches. Several goroutines may use it at once.
//
// Bound: Limits' MaxWatches in all and MaxPerOwner for each owner, past which Put refuses, as
// TestTheStoreKeepsToItsLimits shows; owned and cells index the watches alone.
type Store struct {
	journal *journal.Journal[record]
	name    string
	now     func() time.Time
	limits  Limits
	log     func(line string)

	lock    sync.Mutex
	watches map[watch.Key]kept
	owned   map[string]int                    // how many watches each owner keeps
	cells   map[string]map[watch.Key]struct{} // the keys of the watches of each cell
	lines   int                               // how many lines the journal holds after its header
	stale   bool                              // the journal holds a watch the store no longer keeps, deleted or ended
}

// kept is a watch the store keeps, and its pace.
type kept struct {
	watch watch.Watch
	pace  watch.Pace
}

// compactionSlack is how many lines the journal holds past twice the watches' before the store compacts it, so a
// store of few watches isn't compacted at each change.
const compactionSlack = 64

// Open opens the store o names: it opens its journal, making a new one when there's none, and replays it, keeping
// every watch it holds that hasn't ended, with its pace, even past the limits, as limits made smaller take effect for
// new watches. It returns Check's error for limits Check refuses, and the journal's errors, such as journal.ErrName
// for a name that isn't a file's, and journal.ErrHeader or journal.ErrDamaged for a journal that doesn't read, a line
// that puts a watch without its pace among them.
func Open(o Options) (*Store, error) {
	if err := o.Limits.Check(); err != nil {
		return nil, err
	}
	if o.Now == nil {
		o.Now = time.Now
	}
	j, err := journal.Open[record](journal.Options{Dir: o.Dir, Name: o.Name, Files: o.Files, Log: o.Log})
	if err != nil {
		return nil, err
	}
	s := &Store{
		journal: j, name: o.Name, now: o.Now, limits: o.Limits, log: o.Log,
		watches: make(map[watch.Key]kept), owned: make(map[string]int),
		cells: make(map[string]map[watch.Key]struct{}),
	}
	now := s.now()
	err = j.Replay(func(r record) error {
		s.lines++
		return s.apply(r, now)
	})
	if err != nil {
		j.Close()
		return nil, err
	}
	s.compactIfLong()
	return s, nil
}

// Put keeps a copy of w under key, in place of the watch key had, once the journal has it, with its pace: the pace of
// the watch it replaces, when that hasn't ended and w has its search (watch.Search), as when its device renews it;
// else a new pace, counting from now, with no alert. It returns watch.ErrKey for a key that isn't a watch's; for a key
// with no watch, ErrTooMany when its owner keeps as many as the limits let it, and ErrFull when the store does; and
// the journal's error when it can't keep the line.
func (s *Store) Put(key watch.Key, w watch.Watch) error {
	if err := key.Check(); err != nil {
		return err
	}
	w = clone(w)
	s.lock.Lock()
	defer s.lock.Unlock()
	now := s.now()
	old, isKept := s.watches[key]
	if !isKept {
		switch {
		case s.owned[key.Owner] >= s.limits.MaxPerOwner:
			return ErrTooMany
		case len(s.watches) >= s.limits.MaxWatches:
			return ErrFull
		}
	}
	pace := watch.Pace{Since: now}
	if isKept && !hasEnded(old.watch, now) && w.Search() == old.watch.Search() {
		pace = old.pace
	}
	line, paceLine := stored(w), storedPace(pace)
	if err := s.journal.Append(record{Owner: key.Owner, ID: key.ID, Watch: &line, Pace: &paceLine}); err != nil {
		return err
	}
	s.lines++
	s.keep(key, kept{watch: w, pace: pace})
	s.compactIfLong()
	return nil
}

// Delete removes the watch under key, once the journal has the deletion, and returns ErrNotFound when there's none:
// another key's request names that key's own watch, never the owner's. The watch leaves the store's folder at the
// next compaction, at the latest at the next Expire or Close. It returns watch.ErrKey for a key that isn't a watch's,
// and the journal's error when it can't keep the line.
func (s *Store) Delete(key watch.Key) error {
	if err := key.Check(); err != nil {
		return err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	if k, found := s.watches[key]; !found || hasEnded(k.watch, s.now()) {
		return ErrNotFound
	}
	if err := s.journal.Append(record{Owner: key.Owner, ID: key.ID}); err != nil {
		return err
	}
	s.lines++
	s.drop(key)
	s.stale = true
	s.compactIfLong()
	return nil
}

// Alerted records at as when the watch under key sent its last alert, its pace's Last, once the journal has it, so the
// watch's throttle carries on from it when the store opens again. It returns watch.ErrKey for a key that isn't a
// watch's; ErrNotFound when key has no watch, as when it was deleted or has ended meanwhile; and the journal's error
// when it can't keep the line.
func (s *Store) Alerted(key watch.Key, at time.Time) error {
	if err := key.Check(); err != nil {
		return err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	k, found := s.watches[key]
	if !found || hasEnded(k.watch, s.now()) {
		return ErrNotFound
	}
	k.pace.Last = at
	line := storedPace(k.pace)
	if err := s.journal.Append(record{Owner: key.Owner, ID: key.ID, Pace: &line}); err != nil {
		return err
	}
	s.lines++
	s.watches[key] = k
	s.compactIfLong()
	return nil
}

// Get returns a copy of the watch under key, with its pace, and false when there's none, as when it has ended.
func (s *Store) Get(key watch.Key) (watch.Watch, watch.Pace, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	k, found := s.watches[key]
	if !found || hasEnded(k.watch, s.now()) {
		return watch.Watch{}, watch.Pace{}, false
	}
	return clone(k.watch), k.pace, true
}

// LongestQuietPeriod is the longest quiet period of the watches the store keeps, none that has ended among them, and
// zero when it keeps none: how far back a matcher that starts again reads the listings again, at least, so it counts
// again each one a watch's alert waited for.
func (s *Store) LongestQuietPeriod() time.Duration {
	s.lock.Lock()
	defer s.lock.Unlock()
	now := s.now()
	var longest time.Duration
	for _, k := range s.watches {
		if !hasEnded(k.watch, now) {
			longest = max(longest, k.watch.QuietPeriod)
		}
	}
	return longest
}

// Matching returns the keys of the watches listing l matches, as watch.Match tells, by owner, then ID: none that has
// ended, and none when l's cells name no place (watch.Place). It reads only the watches of the cells of l's place,
// and keeps nothing of l.
func (s *Store) Matching(l nip99.Listing) []watch.Key {
	place, found := watch.Place(l)
	if !found {
		return nil
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	var candidates []watch.Key // a watch with two of the place's cells comes twice
	for length := 1; length <= len(place); length++ {
		for key := range s.cells[place[:length]] {
			candidates = append(candidates, key)
		}
	}
	sortKeys(candidates)
	candidates = slices.Compact(candidates)
	now := s.now()
	var keys []watch.Key
	for _, key := range candidates {
		if k := s.watches[key]; !hasEnded(k.watch, now) && watch.Match(l, k.watch) {
			keys = append(keys, key)
		}
	}
	return keys
}

// Expire drops the watches that have ended, and returns their keys, by owner, then ID, so the matcher drops what it
// keeps for them, such as their throttles. Then, when the journal holds a watch the store no longer keeps, deleted or
// ended, it compacts it, so the watch leaves the store's folder; a compaction that fails is logged, and the next
// Expire tries again.
func (s *Store) Expire() []watch.Key {
	s.lock.Lock()
	defer s.lock.Unlock()
	now := s.now()
	var ended []watch.Key
	for key, k := range s.watches {
		if hasEnded(k.watch, now) {
			s.drop(key)
			ended = append(ended, key)
		}
	}
	s.stale = s.stale || len(ended) > 0
	if s.stale {
		s.compact()
	}
	sortKeys(ended)
	return ended
}

// Close compacts the journal when it holds a watch the store no longer keeps, as Expire does, so a gone watch doesn't
// outlast the store on disk; closes the journal; and lets go of the watches the store holds. Every call after it
// finds no watch and compacts nothing: Get, Matching, Expire and Delete find none, and Put and Close return
// journal.ErrClosed. A compaction that failed is the store's to try again when it opens on the journal.
func (s *Store) Close() error {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.stale {
		s.compact()
	}
	clear(s.watches)
	clear(s.owned)
	clear(s.cells)
	s.stale = false
	return s.journal.Close()
}

// apply applies r, a line of the journal, to the watches at now: a watch put, with its pace, which is gone when it has
// ended by now; the pace of the watch kept under its key; or the key's watch deleted. A line of a watch gone, deleted
// or ended, leaves the journal holding what the store no longer keeps. It refuses, as journal.ErrDamaged, a line that
// puts a watch without its pace, which the store never writes.
func (s *Store) apply(r record, now time.Time) error {
	key := watch.Key{Owner: r.Owner, ID: r.ID}
	switch {
	case r.Watch != nil && r.Pace == nil:
		return fmt.Errorf("watchstore %s: line %d puts a watch without its pace: %w", s.name, s.lines+1,
			journal.ErrDamaged)
	case r.Watch != nil && !hasEnded(watch.Watch(*r.Watch), now):
		s.keep(key, kept{watch: watch.Watch(*r.Watch), pace: watch.Pace(*r.Pace)})
		return nil
	case r.Watch == nil && r.Pace != nil:
		if k, isKept := s.watches[key]; isKept {
			k.pace = watch.Pace(*r.Pace)
			s.watches[key] = k
			return nil
		}
	default:
		s.drop(key)
	}
	s.stale = true
	return nil
}

// compactIfLong compacts the journal once it holds more than twice the watches' lines, and compactionSlack. The
// caller holds the lock, or owns s alone.
func (s *Store) compactIfLong() {
	if s.lines > 2*len(s.watches)+compactionSlack {
		s.compact()
	}
}

// compact compacts the journal to a line for each watch that hasn't ended, so it holds no watch the store no longer
// keeps. A compaction that fails leaves the journal as it was, and is logged; the next change, Expire or Close tries
// again. The caller holds the lock, or owns s alone.
func (s *Store) compact() {
	now := s.now()
	lines := 0
	snapshot := func(yield func(record) bool) {
		for key, k := range s.watches {
			if hasEnded(k.watch, now) {
				continue
			}
			line, pace := stored(k.watch), storedPace(k.pace)
			lines++
			if !yield(record{Owner: key.Owner, ID: key.ID, Watch: &line, Pace: &pace}) {
				return
			}
		}
	}
	if err := s.journal.Compact(snapshot); err != nil {
		s.logf("watchstore %s: compacting the journal failed; lines=%d watches=%d", s.name, s.lines, len(s.watches))
		return
	}
	s.lines, s.stale = lines, false
}

// logf writes a line to the store's log, if it has one.
func (s *Store) logf(format string, values ...any) {
	if s.log != nil {
		s.log(fmt.Sprintf(format, values...))
	}
}

// keep keeps k under key, in place of the watch key had, counting it for its owner when key had none, and indexes it
// by its watch's cells. The caller holds the lock, or owns s alone.
func (s *Store) keep(key watch.Key, k kept) {
	if old, isKept := s.watches[key]; isKept {
		s.unindex(key, old.watch)
	} else {
		s.owned[key.Owner]++
	}
	s.watches[key] = k
	for _, cell := range k.watch.Cells {
		if s.cells[cell] == nil {
			s.cells[cell] = make(map[watch.Key]struct{})
		}
		s.cells[cell][key] = struct{}{}
	}
}

// drop removes the watch under key, if there's one, its count for its owner and its place in the index. The caller
// holds the lock, or owns s alone.
func (s *Store) drop(key watch.Key) {
	old, isKept := s.watches[key]
	if !isKept {
		return
	}
	s.unindex(key, old.watch)
	delete(s.watches, key)
	if s.owned[key.Owner]--; s.owned[key.Owner] == 0 {
		delete(s.owned, key.Owner)
	}
}

// unindex removes key, whose watch is w, from the index of w's cells. The caller holds the lock, or owns s alone.
func (s *Store) unindex(key watch.Key, w watch.Watch) {
	for _, cell := range w.Cells {
		delete(s.cells[cell], key)
		if len(s.cells[cell]) == 0 {
			delete(s.cells, cell)
		}
	}
}

// sortKeys sorts keys by owner, then ID.
func sortKeys(keys []watch.Key) {
	slices.SortFunc(keys, func(a, b watch.Key) int {
		return cmp.Or(cmp.Compare(a.Owner, b.Owner), cmp.Compare(a.ID, b.ID))
	})
}

// clone is a copy of w that shares no list and no pass with it.
func clone(w watch.Watch) watch.Watch {
	w.Cells = slices.Clone(w.Cells)
	w.Topics = slices.Clone(w.Topics)
	w.Labels = slices.Clone(w.Labels)
	w.Kinds = slices.Clone(w.Kinds)
	w.Pass = bytes.Clone(w.Pass)
	return w
}

// hasEnded reports whether w has ended by now: it ends at its Expires.
func hasEnded(w watch.Watch, now time.Time) bool {
	return !now.Before(w.Expires)
}
