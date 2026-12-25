package watchstore_test

import (
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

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

// open opens the store kept in dir on clock, failing the test when it can't, and closes it when the test ends.
func open(t *testing.T, dir string, clock *testkit.ManualClock) *watchstore.Store {
	t.Helper()
	store, err := watchstore.Open(watchstore.Options{Dir: dir, Name: "watches", Now: clock.Now})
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
	got, found := store.Get(key)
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
