// Package removals remembers what has been removed from a relay, for a service that follows the relay's events
// (package follow) and keeps something of them, such as a matcher's counts: the requests to delete events that their
// authors publish (NIP-09, kind 5), which the service reads with the rest, and the evictions the relay's moderation
// sends it (package contract), as a takedown or a request to vanish asks. Before it acts on an event, the service asks
// the memory whether a removal it remembers removes the event's version (Memory.Removes), as when a backfill gives a
// deletion before the event it deletes, newest first; and each new removal says what it removes (Removal.Removes), so
// the service drops what it keeps of it at once.
//
// A request to delete events removes only its own author's events, as NIP-09 says, so no key hides another's: an
// event its e tags name by ID, when that key made it, and every version made up to the request's created_at at an
// address its a tags name that is that key's own. An eviction removes what it names whoever made it, at any version
// and made at any time: events by ID, every version at an address, every event by a key. A blob's hash names nothing
// here.
//
// It remembers every eviction, as only the relay's moderation names them, and at most a limit of the deletions, each
// event or address a request names counted as one, past which it forgets the oldest first: what a forgotten
// deletion removed is taken again if it comes again, as from a relay that kept it. So a flood of deletions can push
// out only deletions, never an eviction. It keeps nothing of a request that names only kinds its owner doesn't
// follow.
//
// A Memory works in memory, with no I/O and no clock, and isn't for several goroutines at once: its owner holds it
// alone while it applies a removal to what the owner keeps, so the two always agree.
//
// Level: molecule.
package removals

import (
	"container/list"
	"math"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// DefaultLimit is how many deletions a Memory remembers when its Options don't say.
const DefaultLimit = 10_000

// DeletionKind is the kind of a request to delete events (NIP-09), which a service follows beside the kinds it keeps,
// so its memory hears of each deletion.
const DeletionKind nostr.Kind = 5

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string { return string(e) }

const (
	// ErrNotDeletion is an event Delete refuses: one of another kind than a request to delete events.
	ErrNotDeletion Error = "removals: not a request to delete events"
	// ErrOptions is options New refuses: a limit below zero.
	ErrOptions Error = "removals: options out of range"
)

// Version is one version of an event, as a removal names it.
type Version struct {
	// Address is the event's address, for a replaceable or an addressable event; the zero Address for any other.
	Address nostr.Address
	// Author is the public key of the event's author, as its pubkey gives it.
	Author string
	// ID is the version's event ID.
	ID string
	// CreatedAt is when the version was made, its created_at, in seconds since 1970 began.
	CreatedAt int64
}

// VersionOf is event's version.
func VersionOf(event nostr.Event) Version {
	address, _ := event.Address()
	return Version{Address: address, Author: event.PubKey, ID: event.ID, CreatedAt: event.CreatedAt}
}

// Removal is what one request to delete events, or one eviction, removes. The zero Removal removes nothing.
type Removal struct {
	ids  map[string]string       // an event ID, and the key whose event it removes, or "" for any key's
	upTo map[nostr.Address]int64 // an address, and the latest created_at of the versions it removes there
	keys map[string]struct{}     // the keys whose every event it removes
}

// Removes reports whether r removes v.
func (r Removal) Removes(v Version) bool {
	if key, isNamed := r.ids[v.ID]; isNamed && (key == "" || key == v.Author) {
		return true
	}
	if upTo, isNamed := r.upTo[v.Address]; isNamed && v.Address != (nostr.Address{}) && v.CreatedAt <= upTo {
		return true
	}
	_, isNamed := r.keys[v.Author]
	return isNamed
}

// Options are what a Memory remembers.
type Options struct {
	// Kinds are the kinds of event the memory's owner follows: it keeps nothing of a request to delete addresses of
	// other kinds, nor of one whose k tags, when it gives them, name only other kinds. None keeps every request.
	Kinds []nostr.Kind
	// Limit is the most deletions it remembers: DefaultLimit when zero.
	Limit int
}

// authored is a key's request to delete the event with an ID, which deletes it only when the event is the key's own.
type authored struct {
	id, key string
}

// tombstone is one deletion a Memory remembers: a key's request to delete an event by its ID, or to delete an
// address's versions, made up to the time upTo keeps for it. One of its two fields is set, and the other is zero.
type tombstone struct {
	address  nostr.Address
	deletion authored
}

// Memory remembers the removals given it: every eviction, and the latest deletions, up to its limit. Make one with
// New.
type Memory struct {
	kinds   []nostr.Kind
	limit   int
	order   list.List                   // every tombstone, the oldest first
	places  map[tombstone]*list.Element // each tombstone's place in order
	upTo    map[nostr.Address]int64     // the latest created_at each address's tombstone removes the versions up to
	evicted Removal                     // what every eviction named
}

// New makes a memory that remembers nothing yet. It returns ErrOptions for a limit below zero.
func New(opts Options) (*Memory, error) {
	if opts.Limit < 0 {
		return nil, ErrOptions
	}
	if opts.Limit == 0 {
		opts.Limit = DefaultLimit
	}
	return &Memory{kinds: slices.Clone(opts.Kinds), limit: opts.Limit, places: map[tombstone]*list.Element{},
		upTo: map[nostr.Address]int64{}, evicted: newRemoval()}, nil
}

// Removes reports whether a removal the memory remembers removes v.
func (m *Memory) Removes(v Version) bool {
	if _, isKept := m.places[tombstone{deletion: authored{id: v.ID, key: v.Author}}]; isKept {
		return true
	}
	if upTo, isKept := m.upTo[v.Address]; isKept && v.Address != (nostr.Address{}) && v.CreatedAt <= upTo {
		return true
	}
	return m.evicted.Removes(v)
}

// Delete remembers request, a key's request to delete events (NIP-09, kind 5), and returns what it removes: the
// events its e tags name by ID, when that key made them; and the versions made up to its created_at at each address
// its a tags name that is that key's own, of a kind the memory's owner follows. It skips a value that names no event
// or address, and the e tags of a request whose k tags name only kinds the owner doesn't follow. It refuses an event
// of another kind with ErrNotDeletion.
func (m *Memory) Delete(request nostr.Event) (Removal, error) {
	if request.Kind != DeletionKind {
		return Removal{}, ErrNotDeletion
	}
	removal := newRemoval()
	if m.followsAny(request.TagValues("k")) {
		for _, eventID := range request.TagValues("e") {
			if nostr.IsEventID(eventID) {
				removal.ids[eventID] = request.PubKey
				m.mark(tombstone{deletion: authored{id: eventID, key: request.PubKey}})
			}
		}
	}
	for _, text := range request.TagValues("a") {
		address, err := nostr.ParseAddress(text)
		if err != nil || address.PubKey != request.PubKey || !m.follows(address.Kind) {
			continue
		}
		removal.upTo[address] = request.CreatedAt
		if kept, isKept := m.upTo[address]; !isKept || request.CreatedAt > kept {
			m.upTo[address] = request.CreatedAt
		}
		m.mark(tombstone{address: address})
	}
	return removal, nil
}

// Evict remembers e, for good, and returns what it removes: the events it names by ID, every version at each address
// it names, and every event by each key it names, whoever made them and whenever. It returns e's refusals, and keeps
// nothing, for an eviction contract's Validate refuses.
func (m *Memory) Evict(e contract.Eviction) (Removal, error) {
	if err := e.Validate(); err != nil {
		return Removal{}, err
	}
	removal := newRemoval()
	for _, eventID := range e.IDs {
		removal.ids[eventID] = ""
		m.evicted.ids[eventID] = ""
	}
	for _, text := range e.Addresses {
		address, err := nostr.ParseAddress(text)
		if err != nil {
			continue // Validate refuses an address ParseAddress does, so none is skipped.
		}
		removal.upTo[address] = math.MaxInt64
		m.evicted.upTo[address] = math.MaxInt64
	}
	for _, key := range e.Keys {
		removal.keys[key] = struct{}{}
		m.evicted.keys[key] = struct{}{}
	}
	return removal, nil
}

// follows reports whether the memory's owner follows kind.
func (m *Memory) follows(kind nostr.Kind) bool {
	return len(m.kinds) == 0 || slices.Contains(m.kinds, kind)
}

// followsAny reports whether the kinds a request's k tags name, when it gives any, include one the memory's owner
// follows: a request that names none may delete any.
func (m *Memory) followsAny(named []string) bool {
	if len(named) == 0 {
		return true
	}
	for _, text := range named {
		if kind, err := strconv.Atoi(text); err == nil && m.follows(nostr.Kind(kind)) {
			return true
		}
	}
	return false
}

// mark makes t the newest tombstone, whether it's new or renewed, and forgets the oldest past the limit.
func (m *Memory) mark(t tombstone) {
	if place, isKept := m.places[t]; isKept {
		m.order.MoveToBack(place)
	} else {
		m.places[t] = m.order.PushBack(t)
	}
	for m.order.Len() > m.limit {
		forgotten := m.order.Remove(m.order.Front()).(tombstone)
		delete(m.places, forgotten)
		if forgotten.deletion == (authored{}) {
			delete(m.upTo, forgotten.address)
		}
	}
}

// newRemoval is a Removal that removes nothing yet, ready to name what it removes.
func newRemoval() Removal {
	return Removal{ids: map[string]string{}, upTo: map[nostr.Address]int64{}, keys: map[string]struct{}{}}
}
