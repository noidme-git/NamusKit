package index_test

import (
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/rank"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestNewRefusesLimitsAnIndexCantKeep(t *testing.T) {
	ranker, err := rank.New(params())
	if err != nil {
		t.Fatalf("rank.New: %v", err)
	}
	clock := testkit.NewManualClock(start)
	tests := []struct {
		name   string
		limits index.Limits
	}{
		{"none, as when a profile leaves them out", index.Limits{}},
		{"no documents", func() index.Limits { l := roomy(); l.Docs = 0; return l }()},
		{"documents below zero", func() index.Limits { l := roomy(); l.Docs = -1; return l }()},
		{"no tombstones", func() index.Limits { l := roomy(); l.Tombstones = 0; return l }()},
		{"tombstones below zero", func() index.Limits { l := roomy(); l.Tombstones = -1; return l }()},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := index.New(ranker, test.limits, clock.Now); !errors.Is(err, index.ErrLimits) {
				t.Errorf("New = %v, want %v", err, index.ErrLimits)
			}
		})
	}
}

func TestTheIndexRefusesADocumentPastItsLimit(t *testing.T) {
	limits := roomy()
	limits.Docs = 2
	w := newWorldWith(t, limits)
	hour := start.Add(time.Hour)
	w.mustDelete(deletion(seller, hour, []string{"e", id(4)}))
	puts := []struct {
		name  string
		event nostr.Event
		want  index.Outcome
	}{
		{"the first", listing(1, "drill"), index.Added},
		{"the second, at the limit", listing(2, "drill"), index.Added},
		{"a third, past it", listing(3, "drill"), index.Full},
		{"a newer version of one held, in its place", version(listing(1, "drill"), 11, hour), index.Replaced},
		{"the third again, still past it", listing(3, "drill"), index.Full},
		{"one it wouldn't take with room, for its own reason", listing(4, "drill"), index.Deleted},
	}
	for _, put := range puts {
		if got := w.put(put.event); got != put.want {
			t.Errorf("%s: Put = %q, want %q", put.name, got, put.want)
		}
	}
	if got := sorted(w.search(text("drill"))); !slices.Equal(got, []int{2, 11}) {
		t.Errorf("at the limit, drill finds %v, want [2 11]", got)
	}
	w.mustDelete(deletion(seller, hour, []string{"e", id(2)}))
	if got := w.put(listing(3, "drill")); got != index.Added {
		t.Errorf("with room again, the third: Put = %q, want %q, as a refusal leaves no trace", got, index.Added)
	}
	if got := sorted(w.search(text("drill"))); !slices.Equal(got, []int{3, 11}) {
		t.Errorf("drill finds %v, want [3 11]", got)
	}
}

func TestTheIndexForgetsItsOldestTombstonesPastItsLimit(t *testing.T) {
	limits := roomy()
	limits.Tombstones = 2
	w := newWorldWith(t, limits)
	half, hour, later := start.Add(30*time.Minute), start.Add(time.Hour), start.Add(time.Hour+time.Minute)
	for n := 1; n <= 4; n++ {
		w.put(listing(n, "drill"))
	}
	deleteAddress := func(n int) { w.mustDelete(deletion(seller, hour, []string{"a", address(n, seller)})) }
	deleteID := func(n int) { w.mustDelete(deletion(seller, hour, []string{"e", id(n)})) }
	steps := []struct {
		name string
		act  func()      // what happens first, if anything
		put  nostr.Event // then the version put
		want index.Outcome
	}{
		{"an address deleted, then an event by ID: the address's tombstone ends its older versions",
			func() { deleteAddress(2); deleteID(9) }, version(listing(2, "drill"), 20, half), index.Unchanged},
		{"a newer version in a held one's place makes no tombstone, so forgets none",
			func() { w.put(version(listing(4, "drill"), 40, half)) }, version(listing(2, "drill"), 20, half),
			index.Unchanged},
		{"a third: the oldest, the address's, forgotten, so its older version comes back",
			func() { deleteAddress(1) }, version(listing(2, "drill"), 20, half), index.Added},
		{"a version newer than a deletion's end, taken in its address's tombstone's place",
			nil, version(listing(1, "drill"), 15, later), index.Added},
		{"which leaves the tombstone no room: the deletion by ID is kept past one more",
			func() { deleteAddress(3) }, listing(9, "drill"), index.Deleted},
		{"a deletion by ID forgotten past the limit lets its event in",
			func() { deleteID(8); deleteAddress(4); deleteID(7) }, listing(8, "drill"), index.Added},
		{"a newer one kept", nil, listing(7, "drill"), index.Deleted},
		{"a held version is no tombstone, and is never forgotten", nil, version(listing(1, "drill"), 11, start),
			index.Unchanged},
		{"a tombstone renewed counts as the newest", func() { deleteID(7); deleteID(6) }, listing(7, "drill"),
			index.Deleted},
	}
	for _, step := range steps {
		if step.act != nil {
			step.act()
		}
		if got := w.put(step.put); got != step.want {
			t.Errorf("%s: Put = %q, want %q", step.name, got, step.want)
		}
	}
}

// sorted is numbers in order, for a test that checks what's found and not its order.
func sorted(numbers []int) []int {
	numbers = slices.Clone(numbers)
	slices.Sort(numbers)
	return numbers
}
