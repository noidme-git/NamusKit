// Package watchstore keeps a matcher's watches (package watch), each under its key.
//
// A watch is kept under its key (watch.Key): its owner, the key that signed the request that put it, and its ID. A
// request reaches only the watches of the key that signs it: another key's delete of an ID finds no watch of its own,
// and its put of the ID keeps a watch of its own beside the owner's, so it can neither replace nor delete the owner's
// watch, nor tell that it's there.
//
// Level: organism.
package watchstore

import (
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/watch"
)

// Error is a refusal of the store's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrNotFound is a key with no watch under it: one never put, or deleted, or another key's.
const ErrNotFound Error = "watchstore: no watch under the key"

// Options say what a store takes from the matcher.
type Options struct {
	// Now is the matcher's clock; nil means the computer's.
	Now func() time.Time
}

// Store is a matcher's watches. Several goroutines may use it at once.
type Store struct {
	now     func() time.Time
	lock    sync.Mutex
	watches map[watch.Key]watch.Watch
}

// Open returns a store, with the options o gives.
func Open(o Options) (*Store, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	return &Store{now: o.Now, watches: make(map[watch.Key]watch.Watch)}, nil
}

// Put keeps w under key, in place of the watch key had. It returns watch.ErrKey for a key that isn't a watch's.
func (s *Store) Put(key watch.Key, w watch.Watch) error {
	if err := key.Check(); err != nil {
		return err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	s.watches[key] = w
	return nil
}

// Delete removes the watch under key, and returns ErrNotFound when there's none: another key's request names that
// key's own watch, never the owner's. It returns watch.ErrKey for a key that isn't a watch's.
func (s *Store) Delete(key watch.Key) error {
	if err := key.Check(); err != nil {
		return err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	if _, found := s.watches[key]; !found {
		return ErrNotFound
	}
	delete(s.watches, key)
	return nil
}

// Get returns the watch under key, and false when there's none.
func (s *Store) Get(key watch.Key) (watch.Watch, bool) {
	s.lock.Lock()
	defer s.lock.Unlock()
	w, found := s.watches[key]
	return w, found
}

// Close closes the store.
func (s *Store) Close() error {
	return nil
}
