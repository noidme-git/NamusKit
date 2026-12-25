package index_test

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// TestNothingEvictedOrDeletedComesBack puts listings, again and out of order, deletes and evicts them and moves the
// clock on, at random from fixed seeds, and checks after every step that the index finds what its rules leave, as a
// model works it out the long way: at each address, the newest version put, unless a deletion of the address ended
// it, an eviction named it, its author deleted it or it has expired. What an eviction named, or its author deleted,
// is never found again, whatever comes after; and Put answers as the rules say.
func TestNothingEvictedOrDeletedComesBack(t *testing.T) {
	const runs, steps = 100, 100
	for seed := range uint64(runs) {
		t.Run(strconv.FormatUint(seed, 10), func(t *testing.T) {
			r := rand.New(rand.NewPCG(seed, 0))
			w, m, listings := newWorld(t), newModel(), pool(r)
			var done []string
			for step := range steps {
				did, err := act(w, m, r, listings)
				done = append(done, did)
				if err == nil {
					err = compare(w, m)
				}
				if err != nil {
					t.Fatalf("step %d, %s: %v\nthe run:\n%s", step, did, err, strings.Join(done, "\n"))
				}
			}
		})
	}
}

// pooled is one version of a listing that a run's steps choose from, made up before the run: a step puts it when it
// chooses it, and again when it chooses it again.
type pooled struct {
	event   nostr.Event
	address nostr.Address
	expires time.Time // when it expires (NIP-40); zero when it gives no expiration
}

// expired reports whether p has expired at now: at its expiration or after.
func (p pooled) expired(now time.Time) bool {
	return !p.expires.IsZero() && !now.Before(p.expires)
}

// String names p in a run's record: its ID, its address and author, and when it was made, after start.
func (p pooled) String() string {
	return fmt.Sprintf("%s (%s by %s, made %s)", short(p.event.ID), p.address.Identifier, short(p.event.PubKey),
		time.Unix(p.event.CreatedAt, 0).Sub(start))
}

// pool makes a run's versions: 30, by 3 keys at 3 addresses each, made in 8 quarter hours from start, so versions
// meet at an address and in a second, their IDs in no order of theirs; a third expire, in the 2 hours after start.
func pool(r *rand.Rand) []pooled {
	ids := r.Perm(1000)
	listings := make([]pooled, 30)
	for n := range listings {
		item, author := 1+r.IntN(3), key(byte(1+r.IntN(3)))
		made := start.Add(time.Duration(r.IntN(8)) * 15 * time.Minute)
		var tags [][]string
		var expires time.Time
		if r.IntN(3) == 0 {
			expires = start.Add(time.Duration(r.IntN(13)) * 10 * time.Minute)
			tags = append(tags, expiration(expires))
		}
		event := madeBy(version(listing(item, "drill", tags...), ids[n], made), author)
		listings[n] = pooled{event: event, address: addressOf(item, author), expires: expires}
	}
	return listings
}

// act takes one step of a run, chosen at random, on the index and the model alike, and says what it did; and gives
// an error when Put answers other than the model says.
func act(w *world, m *model, r *rand.Rand, listings []pooled) (string, error) {
	p := listings[r.IntN(len(listings))]
	by := p.event.PubKey // a deletion's author: p's, or another key a time in four
	if r.IntN(4) == 0 {
		by = listings[r.IntN(len(listings))].event.PubKey
	}
	now := w.clock.Now()
	switch n := r.IntN(100); {
	case n < 40: // a follower gives a version: perhaps again, perhaps late
		did := "put " + p.String()
		want := m.outcome(p, now)
		m.seen[p.event.ID] = p
		if got := w.put(p.event); got != want {
			return did, fmt.Errorf("put = %q, want %q", got, want)
		}
		return did, nil
	case n < 52: // a key asks to delete an event
		w.mustDelete(deletion(by, now, []string{"e", p.event.ID}))
		m.deleted[asked{id: p.event.ID, by: by}] = true
		return fmt.Sprintf("%s deletes %s", short(by), p), nil
	case n < 64: // a key asks to delete an address's versions, up to a time
		upTo := start.Add(time.Duration(r.IntN(8)) * 15 * time.Minute)
		w.mustDelete(deletion(by, upTo, []string{"a", p.address.String()}))
		if by == p.address.PubKey {
			m.ends[p.address] = max(m.ends[p.address], upTo.Unix())
		}
		return fmt.Sprintf("%s deletes %s by %s up to %s", short(by), p.address.Identifier, short(p.address.PubKey),
			upTo.Sub(start)), nil
	case n < 76: // the relay's moderation evicts an event, an address, or a key a time in ten
		var eviction index.Eviction
		did := "evict "
		switch k := r.IntN(10); {
		case k == 0:
			eviction.Keys, did = []string{p.event.PubKey}, did+"key "+short(p.event.PubKey)
		case k < 6:
			eviction.IDs, did = []string{p.event.ID}, did+p.String()
		default:
			eviction.Addresses = []nostr.Address{p.address}
			did += p.address.Identifier + " by " + short(p.address.PubKey)
		}
		w.index.Evict(eviction)
		m.evicted.IDs = append(m.evicted.IDs, eviction.IDs...)
		m.evicted.Addresses = append(m.evicted.Addresses, eviction.Addresses...)
		m.evicted.Keys = append(m.evicted.Keys, eviction.Keys...)
		return did, nil
	default: // time passes
		passed := time.Duration(r.IntN(21)) * time.Minute
		w.clock.Advance(passed)
		return fmt.Sprintf("%s pass, to %s", passed, w.clock.Now().Sub(start)), nil
	}
}

// compare gives an error when the index finds a version an eviction named or its author deleted, finds other than the
// model leaves, or counts other than it finds.
func compare(w *world, m *model) error {
	q := w.query(text("drill"))
	page, err := w.index.Search(q)
	if err != nil {
		return fmt.Errorf("Search: %w", err)
	}
	var got []string
	for _, score := range page.Scores {
		got = append(got, score.ID)
	}
	slices.Sort(got)
	for _, eventID := range got {
		p, isPut := m.seen[eventID]
		switch {
		case !isPut:
			return fmt.Errorf("drill finds %s, never put", short(eventID))
		case m.isEvicted(p):
			return fmt.Errorf("drill finds %s, which an eviction named", p)
		case m.isDeleted(p):
			return fmt.Errorf("drill finds %s, which its author deleted", p)
		}
	}
	if want := m.found(w.clock.Now()); !slices.Equal(got, want) {
		return fmt.Errorf("drill finds %v, want %v", shorts(got), shorts(want))
	}
	tally, err := w.index.Count(q)
	if err != nil {
		return fmt.Errorf("Count: %w", err)
	}
	if tally.Docs != len(got) {
		return fmt.Errorf("it counts %d, but finds %d", tally.Docs, len(got))
	}
	return nil
}

// model is what the index's rules leave, worked out the long way from everything a run did.
type model struct {
	seen    map[string]pooled       // every version put, by ID
	ends    map[nostr.Address]int64 // the latest second its author's deletions ended each address's versions up to
	deleted map[asked]bool          // the events keys asked to delete, whoever made them
	evicted index.Eviction          // everything evictions named
}

// asked is a key's request to delete an event, by its ID.
type asked struct {
	id, by string
}

// newModel gives the model of an empty index.
func newModel() *model {
	return &model{seen: map[string]pooled{}, ends: map[nostr.Address]int64{}, deleted: map[asked]bool{}}
}

// newer reports whether a is a newer version than b, as NIP-01 orders them: made later, or in the same second with
// the lower ID.
func newer(a, b nostr.Event) bool {
	return a.CreatedAt > b.CreatedAt || a.CreatedAt == b.CreatedAt && a.ID < b.ID
}

// newest gives the newest version put at address, if any was.
func (m *model) newest(address nostr.Address) (pooled, bool) {
	var newest pooled
	isPut := false
	for _, p := range m.seen {
		if p.address == address && (!isPut || newer(p.event, newest.event)) {
			newest, isPut = p, true
		}
	}
	return newest, isPut
}

// ended reports whether its author's deletion of p's address ended p: made up to the request's created_at.
func (m *model) ended(p pooled) bool {
	return p.event.CreatedAt <= m.ends[p.address]
}

// isEvicted reports whether an eviction named p: its ID, its address or its author.
func (m *model) isEvicted(p pooled) bool {
	return slices.Contains(m.evicted.IDs, p.event.ID) || slices.Contains(m.evicted.Addresses, p.address) ||
		slices.Contains(m.evicted.Keys, p.event.PubKey)
}

// isDeleted reports whether p's author asked to delete it.
func (m *model) isDeleted(p pooled) bool {
	return m.deleted[asked{id: p.event.ID, by: p.event.PubKey}]
}

// held gives the version the index holds at address: the newest put there, unless a deletion of the address ended
// it, an eviction named it, its author deleted it or it has expired.
func (m *model) held(address nostr.Address, now time.Time) (pooled, bool) {
	p, isPut := m.newest(address)
	if !isPut || m.ended(p) || m.isEvicted(p) || m.isDeleted(p) || p.expired(now) {
		return pooled{}, false
	}
	return p, true
}

// found gives the IDs of the versions the index holds, in order.
func (m *model) found(now time.Time) []string {
	addresses := map[nostr.Address]bool{}
	for _, p := range m.seen {
		addresses[p.address] = true
	}
	var found []string
	for address := range addresses {
		if p, isHeld := m.held(address, now); isHeld {
			found = append(found, p.event.ID)
		}
	}
	slices.Sort(found)
	return found
}

// outcome is what Put answers for p, before the model takes it: Unchanged for a version no newer than one put at its
// address or than the end a deletion made of it; else, in this order, Evicted, Deleted or Expired for one the index
// doesn't take; else Replaced when it held a version there, and Added when it held none.
func (m *model) outcome(p pooled, now time.Time) index.Outcome {
	if newest, isPut := m.newest(p.address); (isPut && !newer(p.event, newest.event)) || m.ended(p) {
		return index.Unchanged
	}
	_, wasHeld := m.held(p.address, now)
	switch {
	case m.isEvicted(p):
		return index.Evicted
	case m.isDeleted(p):
		return index.Deleted
	case p.expired(now):
		return index.Expired
	case wasHeld:
		return index.Replaced
	}
	return index.Added
}

// short is the last four digits of an ID or a key, enough to tell a run's apart.
func short(hex string) string {
	return hex[len(hex)-4:]
}

// shorts is short of each of ids.
func shorts(ids []string) []string {
	out := make([]string, len(ids))
	for n, eventID := range ids {
		out[n] = short(eventID)
	}
	return out
}
