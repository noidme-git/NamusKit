package index_test

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

func TestTheLatestVersionOfAListingWins(t *testing.T) {
	w := newWorld(t)
	w.put(listing(2, "other"))
	hour := start.Add(time.Hour)
	steps := []struct {
		name  string
		put   nostr.Event
		want  index.Outcome
		drill []int // what "drill" finds after it
		saw   []int // what "saw" finds after it
	}{
		{"the first version", version(listing(1, "drill"), 10, start), index.Added, []int{10}, nil},
		{"a newer one replaces it, words and all", version(listing(1, "drill saw"), 20, hour), index.Replaced,
			[]int{20}, []int{20}},
		{"an older one changes nothing", version(listing(1, "drill"), 15, start.Add(time.Minute)), index.Unchanged,
			[]int{20}, []int{20}},
		{"the same one again changes nothing", version(listing(1, "drill saw"), 20, hour), index.Unchanged,
			[]int{20}, []int{20}},
		{"in the same second, a higher ID changes nothing", version(listing(1, "drill"), 30, hour), index.Unchanged,
			[]int{20}, []int{20}},
		{"in the same second, the lower ID replaces it", version(listing(1, "drill"), 5, hour), index.Replaced,
			[]int{5}, nil},
		{"one marked sold replaces it, and is hidden", version(listing(1, "drill saw", []string{"status", "sold"}), 40,
			hour.Add(time.Minute)), index.Replaced, nil, nil},
	}
	for _, step := range steps {
		if got := w.put(step.put); got != step.want {
			t.Errorf("%s: Put = %q, want %q", step.name, got, step.want)
		}
		if got := w.search(text("drill")); !slices.Equal(got, step.drill) {
			t.Errorf("%s: drill finds %v, want %v", step.name, got, step.drill)
		}
		if got := w.search(text("saw")); !slices.Equal(got, step.saw) {
			t.Errorf("%s: saw finds %v, want %v", step.name, got, step.saw)
		}
	}
	if got := w.search(text("drill include:sold")); !slices.Equal(got, []int{40}) {
		t.Errorf("drill include:sold finds %v, want [40]", got)
	}
	if got := w.search(text("other")); !slices.Equal(got, []int{2}) {
		t.Errorf("another listing: other finds %v, want [2]", got)
	}
	theirs := madeBy(version(listing(1, "drill"), 50, start), key(2))
	if got := w.put(theirs); got != index.Added {
		t.Errorf("another key's listing at the same d: Put = %q, want %q", got, index.Added)
	}
	if got := w.search(text("drill include:sold")); !slices.Equal(got, []int{50, 40}) {
		t.Errorf("both addresses: drill include:sold finds %v, want [50 40]", got)
	}
}
