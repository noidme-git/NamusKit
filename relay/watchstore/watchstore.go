// Package watchstore keeps a matcher's watches (package watch), each under its key, so they outlast a restart: in a
// journal (package journal), which the store replays as it opens, then appends a line to for each watch put or
// deleted.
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
// Level: organism.
package watchstore

import (
	"cmp"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// Error is a refusal of the store's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrNotFound is a key with no watch under it: one never put, deleted or ended, or another key's.
const ErrNotFound Error = "watchstore: no watch under the key"

// Options say where a store is kept, and what it takes from the matcher.
type Options struct {
	// Dir is the folder the store's journal is in, which the matcher owns. It must be there already.
	Dir string
	// Name is the journal's file name in Dir.
	Name string
	// Now is the matcher's clock; nil means the computer's.
	Now func() time.Time
	// Files are where the journal is kept; nil means the system's.
	Files journal.Files
	// Log takes a line for each thing the journal recovers from, which names the journal and a count, never a watch;
	// nil means none.
	Log func(line string)
}

// Store is a matcher's watches. Several goroutines may use it at once.
type Store struct {
	journal *journal.Journal[record]
	now     func() time.Time

	lock    sync.Mutex
	watches map[watch.Key]watch.Watch
}

// Open opens the store o names: it opens its journal, making a new one when there's none, and replays it. It returns
// the journal's errors, such as journal.ErrName for a name that isn't a file's, and journal.ErrHeader or
// journal.ErrDamaged for a journal that doesn't read.
func Open(o Options) (*Store, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	j, err := journal.Open[record](journal.Options{Dir: o.Dir, Name: o.Name, Files: o.Files, Log: o.Log})
	if err != nil {
		return nil, err
	}
	s := &Store{journal: j, now: o.Now, watches: make(map[watch.Key]watch.Watch)}
	now := s.now()
	if err := j.Replay(func(r record) error { s.apply(r, now); return nil }); err != nil {
		j.Close()
		return nil, err
	}
	return s, nil
}

// Put keeps w under key, in place of the watch key had, once the journal has it. It returns watch.ErrKey for a key
// that isn't a watch's, and the journal's error when it can't keep the line.
func (s *Store) Put(key watch.Key, w watch.Watch) error {
	if err := key.Check(); err != nil {
		return err
	}
	line := stored(w)
	s.lock.Lock()
	defer s.lock.Unlock()
	if err := s.journal.Append(record{Owner: key.Owner, ID: key.ID, Watch: &line}); err != nil {
		return err
	}
	s.watches[key] = w
	return nil
}

// Delete removes the watch under key, once the journal has the deletion, and returns ErrNotFound when there's none:
// another key's request names that key's own watch, never the owner's. It returns watch.ErrKey for a key that isn't a
// watch's, and the journal's error when it can't keep the line.
func (s *Store) Delete(key watch.Key) error {
	if err := key.Check(); err != nil {
		return err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	if w, found := s.watches[key]; !found || hasEnded(w, s.now()) {
		return ErrNotFound
	}
	if err := s.journal.Append(record{Owner: key.Owner, ID: key.ID}); err != nil {
		return err
	}
	delete(s.watches, key)
	return nil
}

// Get returns the watch under key, and false when there's none, as when it has ended.
func (s *Store) Get(key watch.Key) (watch.Watch, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	w, found := s.watches[key]
	if !found || hasEnded(w, s.now()) {
		return watch.Watch{}, false
	}
	return w, true
}

// Expire drops the watches that have ended, and returns their keys, by owner, then ID, so the matcher drops what it
// keeps for them, such as their throttles.
func (s *Store) Expire() []watch.Key {
	s.lock.Lock()
	defer s.lock.Unlock()
	now := s.now()
	var ended []watch.Key
	for key, w := range s.watches {
		if hasEnded(w, now) {
			delete(s.watches, key)
			ended = append(ended, key)
		}
	}
	slices.SortFunc(ended, func(a, b watch.Key) int {
		return cmp.Or(cmp.Compare(a.Owner, b.Owner), cmp.Compare(a.ID, b.ID))
	})
	return ended
}

// Close closes the store's journal. Every call after it returns journal.ErrClosed, or finds no watch.
func (s *Store) Close() error {
	return s.journal.Close()
}

// apply applies r, a line of the journal, to the watches at now: a watch put that has ended by now is gone, as is
// one deleted.
func (s *Store) apply(r record, now time.Time) {
	key := watch.Key{Owner: r.Owner, ID: r.ID}
	if r.Watch == nil || hasEnded(watch.Watch(*r.Watch), now) {
		delete(s.watches, key)
		return
	}
	s.watches[key] = watch.Watch(*r.Watch)
}

// hasEnded reports whether w has ended by now: it ends at its Expires.
func hasEnded(w watch.Watch, now time.Time) bool {
	return !now.Before(w.Expires)
}
