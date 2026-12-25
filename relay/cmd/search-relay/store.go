package main

import (
	"fmt"
	"slices"
	"sync"
	"sync/atomic"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// generation is what the relay serves from: a profile, and the index of the relay's documents its builder made, by
// its ranking and within its limits.
type generation struct {
	profile *profile
	index   *index.Index
}

// store holds the relay's documents, in the index of the generation it serves from, as its relay holds the events:
// what a follower hands on is put in, an author's request to delete their events applied, what the relay's
// moderation evicts dropped, and what a reconcile finds the relay no longer holds forgotten. It keeps that
// generation's profile the current one: when the profile is loaded again, the next client's message finds a new
// generation, whose index holds every event the last one held, made again by the new profile, and keeps out what the
// last one's evictions named, so a change to what's hidden, how it ranks or what each filter is served reaches every
// listing at once. A new profile whose index can't hold every event held, or that searches other kinds than the relay
// follows, which are its first profile's, is refused, once, and the last one goes on serving.
//
// Goroutines share a store: a message is answered from the generation it finds, while events are put into the index
// the store serves from, and taken out of it, and a rebuild fills the next one, one at a time, so no change made while
// the index is rebuilt is lost.
type store struct {
	profiles func() *profile // the profile as it's loaded now, such as reload.File's Value
	now      func() time.Time
	log      func(line string)
	kinds    []nostr.Kind // the kinds the relay follows: those its first profile searches

	current atomic.Pointer[generation]
	writing sync.Mutex // held by each change to the index served from, and by a rebuild
	refused *profile   // the last profile a rebuild refused, which isn't tried again; under writing
}

// newStore makes a store that serves from an empty index by the profile profiles gives now, and by each it gives
// later, its index on the clock now, and logs its rebuilds to log. It returns the error making the index, which a
// profile the opener loaded never gives.
func newStore(profiles func() *profile, now func() time.Time, log func(line string)) (*store, error) {
	first := profiles()
	held, err := first.newIndex(now)
	if err != nil {
		return nil, err
	}
	s := &store{profiles: profiles, now: now, log: log, kinds: first.kinds}
	s.current.Store(&generation{profile: first, index: held})
	return s, nil
}

// put takes e, an event a follower handed on with its JSON, into the index the store serves from, made a document by
// its profile's builder, and gives what the index did with it; or the doc.Skip the builder skipped it with.
func (s *store) put(e follow.Raw) (index.Outcome, error) {
	s.writing.Lock()
	defer s.writing.Unlock()
	g := s.current.Load()
	d, err := g.profile.builder.StoredEvent(e.Event, e.JSON)
	if err != nil {
		return "", err
	}
	return g.index.Put(d), nil
}

// delete applies request, an author's request to delete events (NIP-09), to the index the store serves from, as
// index.Index's Delete does, and gives its refusal of an event of another kind.
func (s *store) delete(request nostr.Event) error {
	s.writing.Lock()
	defer s.writing.Unlock()
	return s.current.Load().index.Delete(request)
}

// evict drops what eviction names from the index the store serves from, for good, as index.Index's Evict does; a
// rebuild gives the next index what it named.
func (s *store) evict(eviction index.Eviction) {
	s.writing.Lock()
	defer s.writing.Unlock()
	s.current.Load().index.Evict(eviction)
}

// ids gives the IDs of the events the store serves, in the order its index took them, for a reconcile to check
// against the relay.
func (s *store) ids() []string {
	return s.current.Load().index.IDs()
}

// forget drops the documents of the events ids name, which the relay no longer holds, keeping nothing of them, and
// gives how many it dropped.
func (s *store) forget(ids []string) int {
	s.writing.Lock()
	defer s.writing.Unlock()
	return s.current.Load().index.Forget(ids...)
}

// generation gives the generation a message is answered from: the current one, once the store has rebuilt it by the
// profile loaded since, unless it refused that profile or a put or another rebuild holds the store at the time, when
// a later message rebuilds it.
func (s *store) generation() *generation {
	latest := s.profiles()
	g := s.current.Load()
	if latest == g.profile || !s.writing.TryLock() {
		return g
	}
	defer s.writing.Unlock()
	if g = s.current.Load(); latest != g.profile && latest != s.refused {
		g = s.rebuild(g, latest)
	}
	return g
}

// rebuild makes the generation of next: an index of next's, keeping out what last's evictions named, and holding each
// event last's holds, made a document by next's builder, in the order last took them; and serves from it. It refuses
// next, keeping last, when next searches other kinds than the relay follows, or its index can't hold them all, or
// can't be made. A document next's builder skips is left out. The caller holds writing.
func (s *store) rebuild(last *generation, next *profile) *generation {
	if !slices.Equal(next.kinds, s.kinds) {
		s.refuse(next, "the profile loaded again is refused: it searches other kinds than the relay follows, which "+
			"only a restart changes; the last one stays")
		return last
	}
	held, err := next.newIndex(s.now)
	if err != nil {
		s.refuse(next, "the profile loaded again is refused: its index can't be made; the last one stays")
		return last
	}
	held.Evict(last.index.Evictions())
	stored := last.index.Stored()
	var taken, full, leftOut int
	for _, raw := range stored {
		d, err := next.builder.Stored(raw)
		if err != nil {
			leftOut++
			continue
		}
		switch held.Put(d) {
		case index.Added, index.Replaced:
			taken++
		case index.Full:
			full++
		default:
			leftOut++
		}
	}
	if full > 0 {
		s.refuse(next, fmt.Sprintf("the profile loaded again is refused: its index holds %d of the %d documents "+
			"the relay holds; the last one stays", taken, len(stored)))
		return last
	}
	g := &generation{profile: next, index: held}
	s.current.Store(g)
	s.log(fmt.Sprintf("the index is rebuilt by the profile loaded again: %d documents taken, %d left out", taken,
		leftOut))
	return g
}

// refuse keeps next from being tried again, and logs line. The caller holds writing.
func (s *store) refuse(next *profile, line string) {
	s.refused = next
	s.log(line)
}
