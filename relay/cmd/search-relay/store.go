package main

import (
	"fmt"
	"sync"
	"sync/atomic"
	"time"

	"github.com/noidme-git/NamusKit/relay/search/index"
)

// generation is what the relay serves from: a profile, and the index of the relay's documents its builder made, by
// its ranking and within its limits.
type generation struct {
	profile *profile
	index   *index.Index
}

// store holds the relay's documents, in the index of the generation it serves from, and keeps that generation's
// profile the current one: when the profile is loaded again, the next client's message finds a new generation, whose
// index holds every event the last one held, made again by the new profile, so a change to what's hidden, how it
// ranks or what each filter is served reaches every listing at once. A new profile whose index can't hold every event
// held is refused, once, and the last one goes on serving.
//
// Goroutines share a store: a message is answered from the generation it finds, while events are put into the index
// the store serves from and a rebuild fills the next one, one at a time, so no event put while the index is rebuilt
// is lost.
type store struct {
	profiles func() *profile // the profile as it's loaded now, such as reload.File's Value
	now      func() time.Time
	log      func(line string)

	current atomic.Pointer[generation]
	writing sync.Mutex // held by a put and by a rebuild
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
	s := &store{profiles: profiles, now: now, log: log}
	s.current.Store(&generation{profile: first, index: held})
	return s, nil
}

// put takes raw, the bytes an event was stored as, into the index the store serves from, made a document by its
// profile's builder, and gives what the index did with it; or the doc.Skip the builder skipped it with.
func (s *store) put(raw []byte) (index.Outcome, error) {
	s.writing.Lock()
	defer s.writing.Unlock()
	g := s.current.Load()
	d, err := g.profile.builder.Stored(raw)
	if err != nil {
		return "", err
	}
	return g.index.Put(d), nil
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

// rebuild makes the generation of next: an index of next's, holding each event last's holds, made a document by
// next's builder, in the order last took them; and serves from it. It refuses next, keeping last, when next's index
// can't hold them all, or can't be made. A document next's builder skips, such as one of a kind it doesn't search, is
// left out. The caller holds writing.
func (s *store) rebuild(last *generation, next *profile) *generation {
	held, err := next.newIndex(s.now)
	if err != nil {
		s.refuse(next, "the profile loaded again is refused: its index can't be made; the last one stays")
		return last
	}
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
