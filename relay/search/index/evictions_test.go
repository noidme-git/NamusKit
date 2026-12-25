package index_test

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

func TestAnEvictionDropsWhatABanEntryNames(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "drill"))
	w.put(listing(2, "drill"))
	w.put(madeBy(listing(3, "drill"), key(2)))
	w.put(madeBy(listing(4, "drill"), key(2)))
	w.put(listing(5, "drill"))
	steps := []struct {
		name     string
		eviction index.Eviction
		want     []int // what "drill" finds after it
	}{
		{"an event, by its ID", index.Eviction{IDs: []string{id(1)}}, []int{2, 3, 4, 5}},
		{"an address", index.Eviction{Addresses: []nostr.Address{addressOf(2, seller)}}, []int{3, 4, 5}},
		{"a key", index.Eviction{Keys: []string{key(2)}}, []int{5}},
		{"what the index doesn't hold", index.Eviction{IDs: []string{id(9)}, Keys: []string{key(3)}}, []int{5}},
	}
	for _, step := range steps {
		w.index.Evict(step.eviction)
		if got := w.search(text("drill")); !slices.Equal(got, step.want) {
			t.Errorf("%s: drill finds %v, want %v", step.name, got, step.want)
		}
	}
}

func TestEvictionsAreNoTombstonesSoNoLimitForgetsThem(t *testing.T) {
	limits := roomy()
	limits.Tombstones = 1
	w := newWorldWith(t, limits)
	w.index.Evict(index.Eviction{IDs: []string{id(1), id(2), id(3)}})
	w.mustDelete(deletion(seller, start, []string{"e", id(7)}, []string{"e", id(8)}, []string{"e", id(9)}))
	for n := 1; n <= 3; n++ {
		if got := w.put(listing(n, "drill")); got != index.Evicted {
			t.Errorf("listing %d, evicted before three tombstones came past a limit of one: Put = %q, want %q", n,
				got, index.Evicted)
		}
	}
}

func TestWhatAnEvictionNamedIsNeverTakenAgain(t *testing.T) {
	w := newWorld(t)
	w.clock.Advance(day)
	evicted := start.Add(day)
	w.index.Evict(index.Eviction{IDs: []string{id(1)}, Addresses: []nostr.Address{addressOf(2, seller)},
		Keys: []string{key(2)}})
	w.clock.Advance(time.Hour)
	later := evicted.Add(time.Minute)
	puts := []struct {
		name  string
		event nostr.Event
		want  index.Outcome
	}{
		{"an event evicted before it came", listing(1, "drill"), index.Evicted},
		{"a version of an evicted address made before", version(listing(2, "drill"), 20, start), index.Evicted},
		{"one made after", version(listing(2, "drill"), 21, later), index.Evicted},
		{"an evicted key's listing made before", madeBy(listing(3, "drill"), key(2)), index.Evicted},
		{"one made after", madeBy(madeAt(listing(4, "drill"), later), key(2)), index.Evicted},
		{"another listing", listing(5, "drill"), index.Added},
	}
	for _, put := range puts {
		if got := w.put(put.event); got != put.want {
			t.Errorf("%s: Put = %q, want %q", put.name, got, put.want)
		}
	}
	if got := w.search(text("drill")); !slices.Equal(got, []int{5}) {
		t.Errorf("drill finds %v, want [5]", got)
	}
}
