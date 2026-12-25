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

// sorted is numbers in order, for a test that checks what's found and not its order.
func sorted(numbers []int) []int {
	numbers = slices.Clone(numbers)
	slices.Sort(numbers)
	return numbers
}
