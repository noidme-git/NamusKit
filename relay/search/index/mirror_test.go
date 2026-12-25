package index_test

import (
	"reflect"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

func TestIDsGiveTheEventOfEachDocumentHeldInTheOrderTaken(t *testing.T) {
	w := newWorld(t)
	w.put(listing(2, "drill"))
	w.put(listing(1, "saw"))
	w.put(listing(3, "bench"))
	w.put(listing(4, "lathe", []string{"expiration", strconv.FormatInt(start.Add(time.Hour).Unix(), 10)}))
	w.put(listing(5, "vice"))
	w.put(version(listing(2, "drill"), 20, start.Add(time.Minute)))
	w.index.Evict(index.Eviction{IDs: []string{id(5)}})
	w.clock.Advance(2 * time.Hour)
	if got, want := w.index.IDs(), []string{id(1), id(3), id(20)}; !slices.Equal(got, want) {
		t.Errorf("IDs = %v, want %v: the newest version at each address, in the order taken, without what an "+
			"eviction named or what expired", got, want)
	}
}

func TestForgetDropsWhatTheRelayNoLongerHoldsAndKeepsNothingOfIt(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "drill"))
	w.put(listing(2, "drill"))
	w.put(version(listing(3, "drill"), 30, start))
	if got := w.index.Forget(id(1), id(30), id(9), id(1)); got != 2 {
		t.Errorf("Forget = %d, want 2: the documents it held of the IDs", got)
	}
	if got := w.search(text("drill")); !slices.Equal(got, []int{2}) {
		t.Errorf("drill finds %v, want [2]", got)
	}
	// It keeps no tombstone: given again, as an import brings an event back to its relay, each is taken, an older
	// version of its address among them.
	for _, again := range []nostr.Event{listing(1, "drill"), version(listing(3, "drill"), 31, start.Add(-time.Hour))} {
		if got := w.put(again); got != index.Added {
			t.Errorf("%s given again: Put = %q, want %q", again.ID, got, index.Added)
		}
	}
	if got := w.search(text("drill")); !slices.Equal(slices.Sorted(slices.Values(got)), []int{1, 2, 31}) {
		t.Errorf("drill finds %v, want 1, 2 and 31", got)
	}
}

func TestEvictionsCarryWhatEvictNamedIntoANewIndex(t *testing.T) {
	w := newWorld(t)
	w.put(listing(1, "drill"))
	w.index.Evict(index.Eviction{IDs: []string{id(9), id(1)}, Addresses: []nostr.Address{addressOf(3, seller),
		addressOf(2, seller)}, Keys: []string{key(3)}})
	w.index.Evict(index.Eviction{IDs: []string{id(1)}, Keys: []string{key(2)}})
	got := w.index.Evictions()
	want := index.Eviction{IDs: []string{id(1), id(9)}, Addresses: []nostr.Address{addressOf(2, seller),
		addressOf(3, seller)}, Keys: []string{key(2), key(3)}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("Evictions = %+v\nwant %+v: what each named, once, in order", got, want)
	}
	if none := newWorld(t).index.Evictions(); !reflect.DeepEqual(none, index.Eviction{}) {
		t.Errorf("a new index's Evictions = %+v, want none", none)
	}
	next := newWorld(t)
	next.index.Evict(got)
	for _, put := range []nostr.Event{listing(1, "drill"), listing(2, "drill"), madeBy(listing(4, "drill"), key(3))} {
		if outcome := next.put(put); outcome != index.Evicted {
			t.Errorf("%s in the new index: Put = %q, want %q", put.ID, outcome, index.Evicted)
		}
	}
	if outcome := next.put(listing(5, "drill")); outcome != index.Added {
		t.Errorf("a listing no eviction named: Put = %q, want %q", outcome, index.Added)
	}
}
