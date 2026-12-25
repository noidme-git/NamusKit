package watchstore_test

import (
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// now is when the tests below begin: 1,800,000,000 seconds after 1970 began.
var now = time.Unix(1_800_000_000, 0).UTC()

// The owners of the watches below: two public keys, each the signer of its requests' NIP-98 credentials.
var (
	alice = strings.Repeat("a", 64)
	bob   = strings.Repeat("b", 64)
)

// sample is a watch of two cells, a topic and a label, for listings of kind 30402, alerting at most once each 15
// minutes, with a pass of bytes that aren't text, ending a day after now.
func sample() watch.Watch {
	return watch.Watch{
		Cells:          []string{"tdr1v", "u4pru"},
		Topics:         []string{"bikes"},
		LabelNamespace: "org.example.catalogue",
		Labels:         []string{"free"},
		Kinds:          []nostr.Kind{30402},
		QuietPeriod:    15 * time.Minute,
		Pass:           []byte{0x00, 0xff, 0x80, 0x0a},
		Expires:        now.Add(24 * time.Hour),
	}
}

// open opens the store kept in dir on clock, with the default limits.
func open(t *testing.T, dir string, clock *testkit.ManualClock) *watchstore.Store {
	t.Helper()
	return openWith(t, dir, clock, watchstore.DefaultLimits())
}

// openWith opens the store kept in dir on clock, with limits, failing the test when it can't, and closes it when the
// test ends.
func openWith(t *testing.T, dir string, clock *testkit.ManualClock, limits watchstore.Limits) *watchstore.Store {
	t.Helper()
	store, err := watchstore.Open(watchstore.Options{Dir: dir, Name: "watches", Limits: limits, Now: clock.Now})
	if err != nil {
		t.Fatalf("Open = %v", err)
	}
	t.Cleanup(func() { store.Close() })
	return store
}

// put puts w under key, failing the test when the store refuses it.
func put(t *testing.T, store *watchstore.Store, key watch.Key, w watch.Watch) {
	t.Helper()
	if err := store.Put(key, w); err != nil {
		t.Fatalf("Put(%v) = %v", key.ID, err)
	}
}

// holds checks that store holds want under key, or no watch when want is nil.
func holds(t *testing.T, store *watchstore.Store, key watch.Key, want *watch.Watch) {
	t.Helper()
	got, _, found := store.Get(key)
	switch {
	case want == nil && found:
		t.Errorf("Get(%v) found %+v, want none", key.ID, got)
	case want != nil && (!found || !reflect.DeepEqual(got, *want)):
		t.Errorf("Get(%v) = %+v, %v, want %+v", key.ID, got, found, *want)
	}
}

// A watch is its owner's, the key that signs its requests: another key's delete of its ID is refused, as that key
// has no watch of the ID, and another key's put of the ID keeps a watch of its own beside the owner's.
func TestAWatchIsItsOwners(t *testing.T) {
	store := open(t, t.TempDir(), testkit.NewManualClock(now))
	owners, others := watch.Key{Owner: alice, ID: "bikes"}, watch.Key{Owner: bob, ID: "bikes"}
	mine, theirs := sample(), sample()
	theirs.Topics = []string{"books"}

	put(t, store, owners, mine)
	if err := store.Delete(others); !errors.Is(err, watchstore.ErrNotFound) {
		t.Errorf("another key's Delete = %v, want ErrNotFound", err)
	}
	holds(t, store, owners, &mine)

	put(t, store, others, theirs)
	holds(t, store, owners, &mine)
	holds(t, store, others, &theirs)

	if err := store.Delete(owners); err != nil {
		t.Fatalf("the owner's Delete = %v", err)
	}
	holds(t, store, owners, nil)
	holds(t, store, others, &theirs)
	if err := store.Delete(owners); !errors.Is(err, watchstore.ErrNotFound) {
		t.Errorf("Delete of a watch deleted = %v, want ErrNotFound", err)
	}
}

// A key that isn't a watch's, as watch.Key's Check tells, is refused, and nothing is kept under it.
func TestAKeyThatIsntAWatchsIsRefused(t *testing.T) {
	store := open(t, t.TempDir(), testkit.NewManualClock(now))
	tests := []struct {
		name string
		key  watch.Key
	}{
		{"an owner that isn't a public key", watch.Key{Owner: "alice", ID: "bikes"}},
		{"no ID", watch.Key{Owner: alice}},
		{"an ID that isn't UTF-8, which the store would write back as another", watch.Key{Owner: alice, ID: "\xff"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := store.Put(test.key, sample()); !errors.Is(err, watch.ErrKey) {
				t.Errorf("Put = %v, want ErrKey", err)
			}
			holds(t, store, test.key, nil)
			if err := store.Delete(test.key); !errors.Is(err, watch.ErrKey) {
				t.Errorf("Delete = %v, want ErrKey", err)
			}
		})
	}
}

// The watches outlast a restart: the store opened again holds each watch put and not deleted, as it was last put,
// its pass the bytes it was put with.
func TestReplayAfterARestart(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	kept, deleted, replaced := watch.Key{Owner: alice, ID: "bikes"}, watch.Key{Owner: alice, ID: "books"},
		watch.Key{Owner: bob, ID: "bikes"}
	first, newer := sample(), sample()
	newer.Cells, newer.Topics, newer.Labels, newer.Pass = []string{"tdr"}, nil, []string{}, []byte{0xfe}

	store := open(t, dir, clock)
	put(t, store, kept, first)
	put(t, store, deleted, first)
	put(t, store, replaced, first)
	put(t, store, replaced, newer)
	if err := store.Delete(deleted); err != nil {
		t.Fatalf("Delete = %v", err)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	again := open(t, dir, clock)
	holds(t, again, kept, &first)
	holds(t, again, deleted, nil)
	holds(t, again, replaced, &newer)
}

// paceOf is the pace store keeps beside the watch under key, failing the test when it keeps no watch there.
func paceOf(t *testing.T, store *watchstore.Store, key watch.Key) watch.Pace {
	t.Helper()
	_, pace, found := store.Get(key)
	if !found {
		t.Fatalf("Get(%v) found no watch", key.ID)
	}
	return pace
}

// keepsPace checks that store keeps want as the pace of the watch under key, by the step named: the same instants,
// as a journal that writes the times and reads them back keeps them.
func keepsPace(t *testing.T, store *watchstore.Store, key watch.Key, want watch.Pace, step string) {
	t.Helper()
	if got := paceOf(t, store, key); !got.Since.Equal(want.Since) || !got.Last.Equal(want.Last) {
		t.Errorf("%s: the pace of %v is %v, want %v", step, key.ID, got, want)
	}
}

// Beside each watch, the store keeps its pace (watch.Pace): a new watch counts from when it was put, with no alert,
// and Alerted records its last alert. A watch put again with the same search (watch.Search), as when its device
// renews it with another pass or end, keeps its pace; one put again with another search, or another quiet period,
// starts afresh, from when it was put, and so does one put in place of one that has ended, whatever its search.
func TestAWatchKeepsItsPace(t *testing.T) {
	clock := testkit.NewManualClock(now)
	store := open(t, t.TempDir(), clock)
	key := watch.Key{Owner: alice, ID: "bikes"}
	renewed, reordered, another, slower := sample(), sample(), sample(), sample()
	renewed.Pass, renewed.Expires = []byte{0x09}, now.Add(48*time.Hour)
	reordered.Cells = []string{"u4pru", "tdr1v"}
	another.Topics = []string{"books"}
	slower.Topics, slower.QuietPeriod = another.Topics, time.Hour
	steps := []struct {
		name string
		do   func(t *testing.T)
		want watch.Pace
	}{
		{"a new watch counts from when it was put", func(t *testing.T) { put(t, store, key, sample()) },
			watch.Pace{Since: now}},
		{"an alert is its last", func(t *testing.T) {
			if err := store.Alerted(key, now.Add(time.Minute)); err != nil {
				t.Fatalf("Alerted = %v", err)
			}
		}, watch.Pace{Since: now, Last: now.Add(time.Minute)}},
		{"put again with another pass and end, as its device renews it",
			func(t *testing.T) { put(t, store, key, renewed) }, watch.Pace{Since: now, Last: now.Add(time.Minute)}},
		{"put again with its cells in another order", func(t *testing.T) { put(t, store, key, reordered) },
			watch.Pace{Since: now, Last: now.Add(time.Minute)}},
		{"put again with another search", func(t *testing.T) { put(t, store, key, another) },
			watch.Pace{Since: now.Add(4 * time.Minute)}},
		{"put again with another quiet period", func(t *testing.T) { put(t, store, key, slower) },
			watch.Pace{Since: now.Add(5 * time.Minute)}},
	}
	for index, step := range steps { // each a minute after the one before
		if index > 0 {
			clock.Advance(time.Minute)
		}
		step.do(t)
		keepsPace(t, store, key, step.want, step.name)
	}
}

// Alerted records an alert of a watch the store keeps, and refuses, recording nothing, a key that isn't a watch's
// (watch.ErrKey) and one with no watch (ErrNotFound): never put, another key's, deleted, or ended. A watch put in
// place of one that has ended starts afresh, whatever its search.
func TestAlertedFindsOnlyAWatchTheStoreKeeps(t *testing.T) {
	clock := testkit.NewManualClock(now)
	store := open(t, t.TempDir(), clock)
	kept, deleted, ending := watch.Key{Owner: alice, ID: "bikes"}, watch.Key{Owner: alice, ID: "books"},
		watch.Key{Owner: alice, ID: "beds"}
	ends := sample()
	ends.Expires = now.Add(time.Hour)
	put(t, store, kept, sample())
	put(t, store, deleted, sample())
	put(t, store, ending, ends)
	if err := store.Delete(deleted); err != nil {
		t.Fatalf("Delete = %v", err)
	}
	clock.Advance(time.Hour)
	tests := []struct {
		name string
		key  watch.Key
		want error
	}{
		{"a watch the store keeps", kept, nil},
		{"a key that isn't a watch's", watch.Key{Owner: "alice", ID: "bikes"}, watch.ErrKey},
		{"a watch never put", watch.Key{Owner: alice, ID: "boats"}, watchstore.ErrNotFound},
		{"another key's watch of the ID", watch.Key{Owner: bob, ID: "bikes"}, watchstore.ErrNotFound},
		{"a watch deleted", deleted, watchstore.ErrNotFound},
		{"a watch that has ended", ending, watchstore.ErrNotFound},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := store.Alerted(test.key, clock.Now()); !errors.Is(err, test.want) {
				t.Errorf("Alerted = %v, want %v", err, test.want)
			}
		})
	}
	keepsPace(t, store, kept, watch.Pace{Since: now, Last: now.Add(time.Hour)}, "alerted")
	renewed := ends // the same search, put once the watch has ended, before Expire dropped it
	renewed.Expires = now.Add(2 * time.Hour)
	put(t, store, ending, renewed)
	keepsPace(t, store, ending, watch.Pace{Since: now.Add(time.Hour)}, "put in place of one that has ended")
}

// Each watch's pace outlasts a restart: the store opened again keeps each watch's pace as it was, its last alert
// among it, from the line that recorded the alert as from a journal compacted from what the store kept; and a watch
// renewed once the store opened again keeps the pace it read back.
func TestAPaceOutlastsARestart(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	alerted, waiting, goes := watch.Key{Owner: alice, ID: "bikes"}, watch.Key{Owner: bob, ID: "bikes"},
		watch.Key{Owner: alice, ID: "books"}
	renewed := sample()
	renewed.Pass = []byte{0x09}

	store := open(t, dir, clock)
	put(t, store, alerted, sample())
	put(t, store, goes, sample())
	clock.Advance(time.Minute)
	if err := store.Alerted(alerted, clock.Now()); err != nil {
		t.Fatalf("Alerted = %v", err)
	}
	clock.Advance(time.Minute)
	put(t, store, waiting, sample())
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	again := open(t, dir, clock)
	keepsPace(t, again, alerted, watch.Pace{Since: now, Last: now.Add(time.Minute)}, "opened again")
	keepsPace(t, again, waiting, watch.Pace{Since: now.Add(2 * time.Minute)}, "opened again")
	clock.Advance(time.Minute)
	put(t, again, alerted, renewed)
	keepsPace(t, again, alerted, watch.Pace{Since: now, Last: now.Add(time.Minute)}, "renewed once opened again")
	clock.Advance(time.Minute)
	if err := again.Alerted(waiting, clock.Now()); err != nil {
		t.Fatalf("Alerted = %v", err)
	}
	if err := again.Delete(goes); err != nil {
		t.Fatalf("Delete = %v", err)
	}
	again.Expire() // compacts the journal, as it holds a watch deleted
	if err := again.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	compacted := open(t, dir, clock)
	keepsPace(t, compacted, alerted, watch.Pace{Since: now, Last: now.Add(time.Minute)}, "compacted")
	keepsPace(t, compacted, waiting, watch.Pace{Since: now.Add(2 * time.Minute), Last: now.Add(4 * time.Minute)},
		"compacted")
}

// A line that puts a watch without its pace isn't one the store writes: the store refuses to open on it, as on any
// line that isn't its record, naming the line as the journal does, the header its first, rather than read a pace
// that would count every listing ever published as new.
func TestAWatchWithoutItsPaceIsRefused(t *testing.T) {
	dir := t.TempDir()
	type line struct {
		Owner string         `json:"owner"`
		ID    string         `json:"id"`
		Watch map[string]any `json:"watch"`
		Pace  map[string]any `json:"pace,omitempty"`
	}
	written, err := journal.Open[line](journal.Options{Dir: dir, Name: "watches"})
	if err != nil {
		t.Fatal(err)
	}
	w := map[string]any{"cells": []string{"tdr1v"}, "topics": []string{}, "labelNamespace": "", "labels": []string{},
		"kinds": []int{30402}, "quietPeriod": 0, "pass": "AQ==", "expires": now.Add(time.Hour)}
	for _, l := range []line{
		{Owner: alice, ID: "lamps", Watch: w, Pace: map[string]any{"since": now, "last": time.Time{}}},
		{Owner: alice, ID: "bikes", Watch: w},
	} {
		if err := written.Append(l); err != nil {
			t.Fatal(err)
		}
	}
	if err := written.Close(); err != nil {
		t.Fatal(err)
	}
	clock := testkit.NewManualClock(now)
	_, err = watchstore.Open(watchstore.Options{Dir: dir, Name: "watches", Limits: watchstore.DefaultLimits(),
		Now: clock.Now})
	if !errors.Is(err, journal.ErrDamaged) || !strings.Contains(err.Error(), "line 3 ") {
		t.Errorf("Open = %v, want journal.ErrDamaged at line 3", err)
	}
}

// LongestQuietPeriod is the longest quiet period of the watches the store keeps, of none that was deleted or has
// ended, and zero when it keeps none.
func TestLongestQuietPeriod(t *testing.T) {
	clock := testkit.NewManualClock(now)
	store := open(t, t.TempDir(), clock)
	putFor := func(t *testing.T, id string, period, lasts time.Duration) {
		t.Helper()
		w := sample()
		w.QuietPeriod, w.Expires = period, now.Add(lasts)
		put(t, store, watch.Key{Owner: alice, ID: id}, w)
	}
	steps := []struct {
		name string
		do   func(t *testing.T)
		want time.Duration
	}{
		{"none kept", func(*testing.T) {}, 0},
		{"a quarter of an hour, and a day ending in two hours", func(t *testing.T) {
			putFor(t, "quarter", 15*time.Minute, 48*time.Hour)
			putFor(t, "day", 24*time.Hour, 2*time.Hour)
		}, 24 * time.Hour},
		{"and a week", func(t *testing.T) { putFor(t, "week", 7*24*time.Hour, 48*time.Hour) }, 7 * 24 * time.Hour},
		{"the week's deleted", func(t *testing.T) {
			if err := store.Delete(watch.Key{Owner: alice, ID: "week"}); err != nil {
				t.Fatalf("Delete = %v", err)
			}
		}, 24 * time.Hour},
		{"the day's ended", func(*testing.T) { clock.Advance(2 * time.Hour) }, 15 * time.Minute},
	}
	for _, step := range steps {
		step.do(t)
		if got := store.LongestQuietPeriod(); got != step.want {
			t.Errorf("%s: LongestQuietPeriod() = %v, want %v", step.name, got, step.want)
		}
	}
}

// A watch ends at its Expires, on the matcher's clock: from then the store holds no watch under its key, Expire
// drops it, once, and gives its key, and the store opened again doesn't have it.
func TestAWatchEnds(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	soon, later := watch.Key{Owner: alice, ID: "soon"}, watch.Key{Owner: bob, ID: "later"}
	ends, lasts := sample(), sample()
	ends.Expires, lasts.Expires = now.Add(time.Hour), now.Add(2*time.Hour)

	store := open(t, dir, clock)
	put(t, store, soon, ends)
	put(t, store, later, lasts)
	clock.Advance(time.Hour - time.Second)
	holds(t, store, soon, &ends)
	if dropped := store.Expire(); len(dropped) != 0 {
		t.Errorf("Expire() before the end = %v, want none", dropped)
	}

	clock.Advance(time.Second)
	holds(t, store, soon, nil)
	holds(t, store, later, &lasts)
	if err := store.Delete(soon); !errors.Is(err, watchstore.ErrNotFound) {
		t.Errorf("Delete of a watch that has ended = %v, want ErrNotFound", err)
	}
	if dropped := store.Expire(); !reflect.DeepEqual(dropped, []watch.Key{soon}) {
		t.Errorf("Expire() at the end = %v, want %v", dropped, []watch.Key{soon})
	}
	if dropped := store.Expire(); len(dropped) != 0 {
		t.Errorf("Expire() again = %v, want none", dropped)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	again := open(t, dir, clock)
	holds(t, again, soon, nil)
	holds(t, again, later, &lasts)
}

// A watch that ends while the store is closed is gone when it opens again.
func TestAWatchThatEndsWhileClosedIsGone(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	key, w := watch.Key{Owner: alice, ID: "bikes"}, sample()
	store := open(t, dir, clock)
	put(t, store, key, w)
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}
	clock.Advance(w.Expires.Sub(now))

	again := open(t, dir, clock)
	holds(t, again, key, nil)
	if dropped := again.Expire(); len(dropped) != 0 {
		t.Errorf("Expire() = %v, want none: the store never had it", dropped)
	}
}

// The store keeps at most its limits' watches: MaxPerOwner for one owner, and MaxWatches in all, which keys made at
// will could otherwise fill. A watch put again in its own place always fits, and a deleted one makes room.
func TestTheStoreKeepsToItsLimits(t *testing.T) {
	carol := strings.Repeat("c", 64)
	a1, a2, a3 := watch.Key{Owner: alice, ID: "1"}, watch.Key{Owner: alice, ID: "2"}, watch.Key{Owner: alice, ID: "3"}
	b1, c1 := watch.Key{Owner: bob, ID: "1"}, watch.Key{Owner: carol, ID: "1"}
	store := openWith(t, t.TempDir(), testkit.NewManualClock(now), watchstore.Limits{MaxPerOwner: 2, MaxWatches: 3})
	steps := []struct {
		name    string
		key     watch.Key
		deletes bool
		want    error
	}{
		{name: "alice's first", key: a1},
		{name: "alice's second", key: a2},
		{name: "alice's third, past her most", key: a3, want: watchstore.ErrTooMany},
		{name: "alice's first again, in its place", key: a1},
		{name: "bob's first", key: b1},
		{name: "carol's first, past the store's most", key: c1, want: watchstore.ErrFull},
		{name: "alice deletes her second", key: a2, deletes: true},
		{name: "carol's first, in the room it left", key: c1},
		{name: "alice's third, past the store's most", key: a3, want: watchstore.ErrFull},
	}
	for _, step := range steps {
		var err error
		if step.deletes {
			err = store.Delete(step.key)
		} else {
			err = store.Put(step.key, sample())
		}
		if !errors.Is(err, step.want) {
			t.Errorf("%s: %v, want %v", step.name, err, step.want)
		}
	}
	w := sample()
	holds(t, store, a1, &w)
	holds(t, store, a3, nil)
	holds(t, store, c1, &w)
}

// A closed store holds no watch: Get, Matching and Expire find none, Delete finds none to delete, and Put and Close
// return journal.ErrClosed, so a matcher still running after Close alerts no one from it.
func TestAClosedStoreHoldsNoWatch(t *testing.T) {
	clock := testkit.NewManualClock(now)
	store := open(t, t.TempDir(), clock)
	key, w := watch.Key{Owner: alice, ID: "bikes"}, sample()
	w.Expires = now.Add(time.Hour)
	l := nip99.Listing{
		Address: nostr.Address{Kind: 30402, PubKey: strings.Repeat("5", 64), Identifier: "lamp-1"},
		Cells:   []string{"tdr", "tdr1", "tdr1v"},
		Topics:  []string{"bikes"},
		Labels:  []nip99.Label{{Value: "free", Namespace: w.LabelNamespace}},
	}
	put(t, store, key, w)
	matching(t, store, l, key.ID)
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	holds(t, store, key, nil)
	matching(t, store, l)
	if err := store.Delete(key); !errors.Is(err, watchstore.ErrNotFound) {
		t.Errorf("Delete after Close = %v, want ErrNotFound", err)
	}
	if err := store.Put(key, w); !errors.Is(err, journal.ErrClosed) {
		t.Errorf("Put after Close = %v, want journal.ErrClosed", err)
	}
	clock.Advance(time.Hour)
	if dropped := store.Expire(); len(dropped) != 0 {
		t.Errorf("Expire() after Close = %v, want none", dropped)
	}
	if err := store.Close(); !errors.Is(err, journal.ErrClosed) {
		t.Errorf("Close again = %v, want journal.ErrClosed", err)
	}
}

// A watch that has ended keeps its place until Expire drops it, so what the store holds stays within its limits.
func TestAnEndedWatchMakesRoomOnceDropped(t *testing.T) {
	clock := testkit.NewManualClock(now)
	store := openWith(t, t.TempDir(), clock, watchstore.Limits{MaxPerOwner: 1, MaxWatches: 10})
	first, second := watch.Key{Owner: alice, ID: "1"}, watch.Key{Owner: alice, ID: "2"}
	w := sample()
	put(t, store, first, w)
	clock.Advance(w.Expires.Sub(now))
	if err := store.Put(second, w); !errors.Is(err, watchstore.ErrTooMany) {
		t.Errorf("Put before Expire = %v, want ErrTooMany", err)
	}
	store.Expire()
	w.Expires = clock.Now().Add(time.Hour)
	put(t, store, second, w)
}

func TestLimits(t *testing.T) {
	if got, want := watchstore.DefaultLimits(), (watchstore.Limits{MaxPerOwner: 32, MaxWatches: 10_000}); got != want {
		t.Errorf("DefaultLimits() = %+v, want %+v", got, want)
	}
	tests := []struct {
		name   string
		limits watchstore.Limits
	}{
		{"none for an owner", watchstore.Limits{MaxPerOwner: 0, MaxWatches: 10}},
		{"none in all", watchstore.Limits{MaxPerOwner: 1, MaxWatches: 0}},
		{"fewer than none", watchstore.Limits{MaxPerOwner: -1, MaxWatches: -1}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := test.limits.Check(); !errors.Is(err, watchstore.ErrLimits) {
				t.Errorf("Check() = %v, want ErrLimits", err)
			}
			_, err := watchstore.Open(watchstore.Options{Dir: t.TempDir(), Name: "watches", Limits: test.limits})
			if !errors.Is(err, watchstore.ErrLimits) {
				t.Errorf("Open = %v, want ErrLimits", err)
			}
		})
	}
}

// A watch put is the store's own: what the caller does afterwards with the lists and the pass it put, or with those
// of a watch Get returned, changes nothing the store holds.
func TestTheStoreKeepsItsOwnCopy(t *testing.T) {
	store := open(t, t.TempDir(), testkit.NewManualClock(now))
	key, w := watch.Key{Owner: alice, ID: "bikes"}, sample()
	put(t, store, key, w)
	w.Cells[0], w.Topics[0], w.Labels[0], w.Kinds[0], w.Pass[0] = "zzzzz", "z", "z", 1, 0x7f
	got, _, _ := store.Get(key)
	got.Cells[1], got.Pass[1] = "yyyyy", 0x01
	want := sample()
	holds(t, store, key, &want)
}

// The journal stays about as long as the watches the store keeps, however often they're replaced, deleted or end,
// and the store opened again holds the same watches.
func TestTheJournalStaysAboutAsLongAsTheWatches(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	kept, deleted, w := watch.Key{Owner: alice, ID: "bikes"}, watch.Key{Owner: bob, ID: "books"}, sample()
	short := sample()
	short.Expires = now.Add(time.Minute)

	store := open(t, dir, clock)
	for range 300 {
		put(t, store, kept, w)
	}
	for range 100 {
		put(t, store, deleted, w)
		if err := store.Delete(deleted); err != nil {
			t.Fatalf("Delete = %v", err)
		}
	}
	for index := range 30 {
		put(t, store, watch.Key{Owner: bob, ID: strconv.Itoa(index)}, short)
	}
	clock.Advance(time.Minute)
	store.Expire()
	for range 100 {
		put(t, store, kept, w)
	}
	data, err := os.ReadFile(filepath.Join(dir, "watches"))
	if err != nil {
		t.Fatal(err)
	}
	if lines := bytes.Count(data, []byte("\n")); lines > 100 {
		t.Errorf("the journal holds %d lines for one watch, after 630 changes", lines)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	again := open(t, dir, clock)
	holds(t, again, kept, &w)
	holds(t, again, deleted, nil)
	holds(t, again, watch.Key{Owner: bob, ID: "0"}, nil)
}

// failingRenames are the system's files, but a rename fails, as on a full disk, so a compaction can't put its file in
// place.
type failingRenames struct{ journal.Files }

// Rename refuses.
func (failingRenames) Rename(from, to string) error {
	return errors.New("rename refused")
}

// A compaction that fails leaves the journal and the store as they were, and writes a line to the store's log, whose
// privacy TestTheStoreLogsCountsOnly checks; the store opened again holds the same watch.
func TestACompactionThatFailsIsLogged(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	// A new journal is put in place by a rename too, so it's made first.
	if err := open(t, dir, clock).Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}
	var lines []string
	store, err := watchstore.Open(watchstore.Options{
		Dir: dir, Name: "watches", Limits: watchstore.DefaultLimits(), Now: clock.Now,
		Files: failingRenames{journal.SystemFiles()}, Log: func(line string) { lines = append(lines, line) },
	})
	if err != nil {
		t.Fatalf("Open = %v", err)
	}
	key, w := watch.Key{Owner: alice, ID: "bikes"}, sample()
	for range 100 {
		put(t, store, key, w)
	}
	holds(t, store, key, &w)
	if len(lines) == 0 {
		t.Error("no line logged")
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}

	again := open(t, dir, clock)
	holds(t, again, key, &w)
}

// A closed store tries nothing more: once the compaction Close tries fails, Expire and Close try none, and log
// nothing, though the journal still holds the watch deleted, which the store opened again finds gone.
func TestAClosedStoreTriesNoMoreCompactions(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	// A new journal is put in place by a rename too, so it's made first.
	if err := open(t, dir, clock).Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}
	var lines []string
	store, err := watchstore.Open(watchstore.Options{
		Dir: dir, Name: "watches", Limits: watchstore.DefaultLimits(), Now: clock.Now,
		Files: failingRenames{journal.SystemFiles()}, Log: func(line string) { lines = append(lines, line) },
	})
	if err != nil {
		t.Fatalf("Open = %v", err)
	}
	key := watch.Key{Owner: alice, ID: "bikes"}
	put(t, store, key, sample())
	if err := store.Delete(key); err != nil {
		t.Fatalf("Delete = %v", err)
	}
	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}
	tried := len(lines)
	if tried == 0 {
		t.Error("no line logged for the compaction Close tried")
	}

	store.Expire()
	store.Close()
	if len(lines) != tried {
		t.Errorf("the closed store logged %q", lines[tried:])
	}
	holds(t, open(t, dir, clock), key, nil)
}

// matching checks that store finds the watches of want, by their IDs in alice's keys, for l, in their order.
func matching(t *testing.T, store *watchstore.Store, l nip99.Listing, want ...string) {
	t.Helper()
	var keys []watch.Key
	for _, id := range want {
		keys = append(keys, watch.Key{Owner: alice, ID: id})
	}
	if got := store.Matching(l); !reflect.DeepEqual(got, keys) {
		t.Errorf("Matching = %v, want %v", got, keys)
	}
}

// Matching finds the watches a listing matches, as watch.Match tells, by the cells of the listing's place: none
// elsewhere, none another field of the listing leaves out, none that has ended; each once, by owner and then ID, as
// the watches stand after each put, deletion and restart.
func TestMatching(t *testing.T) {
	dir, clock := t.TempDir(), testkit.NewManualClock(now)
	l := nip99.Listing{
		Address: nostr.Address{Kind: 30402, PubKey: strings.Repeat("5", 64), Identifier: "lamp-1"},
		Cells:   []string{"tdr", "tdr1", "tdr1v", "tdr1vx"},
		Topics:  []string{"bikes"},
	}
	watches := []struct {
		id     string
		cells  []string
		topics []string
		ends   time.Duration
	}{
		{"in its cell", []string{"tdr1vx"}, []string{"bikes"}, 24 * time.Hour},
		{"in a coarser cell", []string{"tdr"}, nil, 24 * time.Hour},
		{"in two of its cells", []string{"tdr", "tdr1v"}, nil, 24 * time.Hour},
		{"ending soon", []string{"tdr1"}, nil, time.Hour},
		{"elsewhere", []string{"u4pru"}, nil, 24 * time.Hour},
		{"in the next cell", []string{"tdr1vy"}, nil, 24 * time.Hour},
		{"of another topic", []string{"tdr1v"}, []string{"books"}, 24 * time.Hour},
	}
	store := open(t, dir, clock)
	for _, each := range watches {
		w := sample()
		w.Cells, w.Topics, w.Labels, w.Expires = each.cells, each.topics, nil, now.Add(each.ends)
		put(t, store, watch.Key{Owner: alice, ID: each.id}, w)
	}
	matching(t, store, l, "ending soon", "in a coarser cell", "in its cell", "in two of its cells")

	clock.Advance(time.Hour)
	matching(t, store, l, "in a coarser cell", "in its cell", "in two of its cells")

	if err := store.Delete(watch.Key{Owner: alice, ID: "in its cell"}); err != nil {
		t.Fatalf("Delete = %v", err)
	}
	moved := sample()
	moved.Cells, moved.Labels = []string{"u4pru"}, nil
	put(t, store, watch.Key{Owner: alice, ID: "in a coarser cell"}, moved)
	matching(t, store, l, "in two of its cells")

	if err := store.Close(); err != nil {
		t.Fatalf("Close = %v", err)
	}
	again := open(t, dir, clock)
	matching(t, again, l, "in two of its cells")
	l.Cells = []string{"tdr1vx", "u4"}
	matching(t, again, l)
}
