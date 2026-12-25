package main

import (
	"container/heap"
	"context"
	"fmt"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
)

// defaultMaxKnown is the most keys a namespace's relay knows at once when its profile gives no bound: some megabytes.
const defaultMaxKnown = 100_000

// knownProfile is how a namespace's relay comes to know a key, for relayKnown uploaders: by an event of the key's that
// the relay accepted, of the kinds it names, for a while after the latest one; and how many keys it knows at once.
type knownProfile struct {
	// Kinds are the kinds of the events whose authors the relay knows; none means every kind. Name them where the
	// relay takes some kind from anyone, as gift wraps, whose authors are keys made for one message.
	Kinds []nostr.Kind `json:"kinds"`
	// For is how long a key stays known after its latest such event; zero keeps it known while the bound keeps it.
	For config.Duration `json:"for"`
	// MaxKeys is the most keys known at once, those seen least recently forgotten first; zero keeps defaultMaxKnown.
	MaxKeys int `json:"maxKeys"`
}

// given reports whether the profile gives any of the known keys' settings.
func (p knownProfile) given() bool {
	return len(p.Kinds) > 0 || p.For != 0 || p.MaxKeys != 0
}

// knownAuthors is the keys a namespace's relay knows, as relayKnown uploaders ask by default (contract.KnownKeys):
// the authors of the events the relay accepted, as a follower reads them from the relay, its stored events, through
// the relay's scan where it has one, and then those that arrive. A key is known from its latest event, or from when
// that event was read if it's dated later, for the profile's For; at most MaxKeys keys are known, and those seen
// least recently go first.
//
// It stands in for the gate's record of logins until that record comes with the gate: so a key that has published
// nothing on the relay yet, as a new seller before their first listing, isn't known. It keeps the keys in memory
// only, so it reads the stored events again each time it starts; until it has, it knows only the keys of the events
// read so far, and ready says when it has. It logs nothing of its own: its follower's lines name no event or key.
// Several goroutines may ask it at once.
//
// Bound: knownProfile.MaxKeys, the keys seen least recently forgotten first, as TestKnownAuthors shows.
type knownAuthors struct {
	follower *follow.Follower
	knownFor time.Duration
	maxKeys  int
	now      func() time.Time
	read     chan struct{} // closed once the follower has first read the relay's stored events
	readOnce sync.Once

	lock  sync.Mutex
	byKey map[string]*knownAuthor
	byAge authorAges // a heap of the same authors, the one seen least recently first
}

// knownAuthor is a key the relay knows, and when it was last seen.
type knownAuthor struct {
	key  string
	seen time.Time
	at   int // its place in the heap
}

// newKnownAuthors makes the keys the relay's events make known, by p, as relay's follower reads them, its stored
// events through the relay's scan where it has one, as a scan reads a second's events whole. The options are its
// follower's, as package follow takes them, but for their Stored, which the link gives; its mode, which reads the
// stored events and then those that arrive; its resume point, which it has none of; and the IDs it remembers, a
// page's: an event read twice is no harm. It refuses a MaxKeys below zero, and returns follow.New's error for a filter
// of p's kinds no follower reads.
func newKnownAuthors(relay relaylink.Link, p knownProfile, options follow.Options) (*knownAuthors, error) {
	if p.MaxKeys < 0 {
		return nil, fmt.Errorf("known keys: maxKeys %w", belowZero)
	}
	k := &knownAuthors{knownFor: time.Duration(p.For), maxKeys: p.MaxKeys, now: time.Now, read: make(chan struct{}),
		byKey: map[string]*knownAuthor{}}
	if options.Clock != nil {
		k.now = options.Clock.Now
	}
	if k.maxKeys == 0 {
		k.maxKeys = defaultMaxKnown
	}
	filter := nostr.Filter{Kinds: p.Kinds}
	if p.For > 0 {
		since := k.now().Add(-time.Duration(p.For)).Unix()
		filter.Since = &since
	}
	told := options.OnState
	options.OnState = func(state follow.State) {
		if state == follow.Live {
			k.readOnce.Do(func() { close(k.read) })
		}
		if told != nil {
			told(state)
		}
	}
	options.Mode, options.Resume, options.Window = follow.BackfillThenLive, nil, follow.DefaultPage
	follower, err := relay.Follower(filter, options)
	if err != nil {
		return nil, err
	}
	k.follower = follower
	return k, nil
}

// ready is closed once the follower has first read the relay's stored events, and so knows every key the relay knew
// as it started; it stays closed while the follower reads the relay again after losing it.
func (k *knownAuthors) ready() <-chan struct{} {
	return k.read
}

// run follows the relay, and knows each event's author as it's read, until ctx ends, when it returns ctx's error.
func (k *knownAuthors) run(ctx context.Context) error {
	return k.follower.Run(ctx, func(e nostr.Event) error {
		seen := time.Unix(e.CreatedAt, 0)
		if now := k.now(); seen.After(now) {
			seen = now
		}
		k.remember(e.PubKey, seen)
		return nil
	})
}

// IsKnown reports whether the relay knows key at now: whether an event of the key's was seen, and now is within For
// of the latest.
func (k *knownAuthors) IsKnown(key string, now time.Time) bool {
	k.lock.Lock()
	defer k.lock.Unlock()
	author, isKnown := k.byKey[key]
	return isKnown && (k.knownFor == 0 || now.Before(author.seen.Add(k.knownFor)))
}

// remember knows key as seen at seen, or later, if it was. With the bound reached, it forgets the key seen least
// recently for it, or, when key was seen before every key it knows, doesn't take it.
func (k *knownAuthors) remember(key string, seen time.Time) {
	k.lock.Lock()
	defer k.lock.Unlock()
	if author, isKnown := k.byKey[key]; isKnown {
		if seen.After(author.seen) {
			author.seen = seen
			heap.Fix(&k.byAge, author.at)
		}
		return
	}
	if len(k.byAge) >= k.maxKeys {
		if !seen.After(k.byAge[0].seen) {
			return
		}
		oldest, _ := heap.Pop(&k.byAge).(*knownAuthor)
		delete(k.byKey, oldest.key)
	}
	author := &knownAuthor{key: key, seen: seen}
	heap.Push(&k.byAge, author)
	k.byKey[key] = author
}

// authorAges is a heap of known authors (container/heap), the one seen least recently first.
type authorAges []*knownAuthor

// Len is how many authors the heap holds.
func (h authorAges) Len() int { return len(h) }

// Less reports whether author i was seen before author j.
func (h authorAges) Less(i, j int) bool { return h[i].seen.Before(h[j].seen) }

// Swap swaps authors i and j, and the places they keep.
func (h authorAges) Swap(i, j int) {
	h[i], h[j] = h[j], h[i]
	h[i].at, h[j].at = i, j
}

// Push adds an author at the heap's end, as container/heap asks.
func (h *authorAges) Push(x any) {
	author, _ := x.(*knownAuthor)
	author.at = len(*h)
	*h = append(*h, author)
}

// Pop takes the author at the heap's end, as container/heap asks.
func (h *authorAges) Pop() any {
	old := *h
	author := old[len(old)-1]
	old[len(old)-1] = nil
	*h = old[:len(old)-1]
	return author
}
