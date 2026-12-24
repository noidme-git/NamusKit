package followtest_test

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

var _ follow.Source = (*followtest.Source)(nil)

// event is a test event by the author given, of the kind given, made at createdAt, with the tags given: its ID is n
// in 64 hex digits, so IDs sort as their numbers do.
func event(n int, author string, kind nostr.Kind, createdAt int64, tags ...[]string) nostr.Event {
	if tags == nil {
		tags = [][]string{}
	}
	return nostr.Event{ID: fmt.Sprintf("%064x", n), PubKey: strings.Repeat(author, 64), CreatedAt: createdAt,
		Kind: kind, Tags: tags, Sig: strings.Repeat("0", 128)}
}

// read gives the events a read of f gives, by the numbers their IDs were made from, until it ends or has given most.
func read(t *testing.T, events func(func(nostr.Event, error) bool), most int) []int {
	t.Helper()
	var got []int
	for e, err := range events {
		if err != nil {
			t.Fatalf("the read broke: %v", err)
		}
		var n int
		fmt.Sscanf(e.ID, "%x", &n)
		got = append(got, n)
		if len(got) == most {
			break
		}
	}
	return got
}

func number(n int64) *int64 {
	return &n
}

func TestAStoredReadGivesTheNewestFirst(t *testing.T) {
	source := followtest.NewSource()
	source.Store(event(1, "a", 1, 100), event(3, "a", 1, 200), event(2, "a", 1, 200), event(4, "a", 1, 300),
		event(5, "a", 7, 250))
	tests := []struct {
		name   string
		filter nostr.Filter
		want   []int
	}{
		{"newest first, the lowest ID first in one second", nostr.Filter{Kinds: []nostr.Kind{1}}, []int{4, 2, 3, 1}},
		{"a limit keeps the newest", nostr.Filter{Kinds: []nostr.Kind{1}, Limit: number(2)}, []int{4, 2}},
		{"since and until are included", nostr.Filter{Kinds: []nostr.Kind{1}, Since: number(200),
			Until: number(200)}, []int{2, 3}},
		{"since alone", nostr.Filter{Since: number(250)}, []int{4, 5}},
		{"a limit of none", nostr.Filter{Limit: number(0)}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			events, err := source.Events(context.Background(), test.filter, false)
			if err != nil {
				t.Fatal(err)
			}
			if got := read(t, events, 0); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestTheRelayKeepsWhatARelayKeeps(t *testing.T) {
	tests := []struct {
		name    string
		publish []nostr.Event
		want    []int
	}{
		{"an event once", []nostr.Event{event(1, "a", 1, 100), event(1, "a", 1, 100)}, []int{1}},
		{"the newest version of a replaceable event", []nostr.Event{event(1, "a", 0, 100), event(2, "a", 0, 200),
			event(3, "a", 0, 150), event(4, "b", 0, 50)}, []int{2, 4}},
		{"of one second's versions, the lowest ID", []nostr.Event{event(2, "a", 10002, 100),
			event(1, "a", 10002, 100), event(3, "a", 10002, 100)}, []int{1}},
		{"the newest version at each address", []nostr.Event{event(1, "a", 30402, 100, []string{"d", "x"}),
			event(2, "a", 30402, 100, []string{"d", "y"}), event(3, "a", 30402, 200, []string{"d", "x"})},
			[]int{3, 2}},
		{"no ephemeral event", []nostr.Event{event(1, "a", 20001, 100)}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			source := followtest.NewSource()
			source.Publish(test.publish...)
			events, err := source.Events(context.Background(), nostr.Filter{}, false)
			if err != nil {
				t.Fatal(err)
			}
			if got := read(t, events, 0); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestALiveReadGivesOnlyWhatArrivesAfterIt(t *testing.T) {
	source := followtest.NewSource()
	source.Store(event(1, "a", 1, 100))
	ctx, cancel := context.WithCancel(context.Background())
	events, err := source.Events(ctx, nostr.Filter{Kinds: []nostr.Kind{1, 20001}}, true)
	if err != nil {
		t.Fatal(err)
	}
	source.Publish(event(2, "a", 1, 50), event(3, "a", 7, 300), event(4, "a", 20001, 400), event(5, "a", 1, 200),
		event(1, "a", 1, 100), event(6, "a", 1, 500))
	if got, want := read(t, events, 4), []int{2, 4, 5, 6}; !slices.Equal(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	cancel()
	events, err = source.Events(ctx, nostr.Filter{}, true)
	if !errors.Is(err, context.Canceled) || events != nil {
		t.Errorf("a read after its context ended: %v, want context.Canceled", err)
	}
}

func TestALiveReadEndsWithItsContextsError(t *testing.T) {
	source := followtest.NewSource()
	ctx, cancel := context.WithCancel(context.Background())
	events, err := source.Events(ctx, nostr.Filter{}, true)
	if err != nil {
		t.Fatal(err)
	}
	cancel()
	var last error
	for _, err := range events {
		last = err
	}
	if !errors.Is(last, context.Canceled) {
		t.Errorf("the read ended with %v, want context.Canceled", last)
	}
}

func TestADuplicateGoesToTheLiveReadsAndIsntStored(t *testing.T) {
	source := followtest.NewSource()
	events, err := source.Events(context.Background(), nostr.Filter{Kinds: []nostr.Kind{1}}, true)
	if err != nil {
		t.Fatal(err)
	}
	source.Publish(event(1, "a", 1, 100))
	source.Duplicate(event(1, "a", 1, 100), event(2, "a", 7, 100), event(3, "a", 1, 50))
	if got, want := read(t, events, 3), []int{1, 1, 3}; !slices.Equal(got, want) {
		t.Errorf("the live read gave %v, want %v", got, want)
	}
	stored, err := source.Events(context.Background(), nostr.Filter{}, false)
	if err != nil {
		t.Fatal(err)
	}
	if got, want := read(t, stored, 0), []int{1}; !slices.Equal(got, want) {
		t.Errorf("stored %v, want %v", got, want)
	}
}

// A delete on the relay's own machine takes events off it without a word to the reads open, as no message carries it.
func TestRemoveTakesEventsOffAsALocalDeleteDoes(t *testing.T) {
	source := followtest.NewSource()
	source.Store(event(1, "a", 1, 100), event(2, "a", 1, 200), event(3, "a", 1, 300))
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	live, err := source.Events(ctx, nostr.Filter{Kinds: []nostr.Kind{1}}, true)
	if err != nil {
		t.Fatal(err)
	}
	source.Remove(event(2, "a", 1, 200).ID, event(9, "a", 1, 900).ID)
	source.Publish(event(4, "a", 1, 400))
	if got := read(t, live, 1); !slices.Equal(got, []int{4}) {
		t.Errorf("the live read gave %v, want only the event that arrived after the delete", got)
	}
	stored, err := source.Events(t.Context(), nostr.Filter{Kinds: []nostr.Kind{1}}, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := read(t, stored, 10); !slices.Equal(got, []int{4, 3, 1}) {
		t.Errorf("a stored read gave %v, want [4 3 1]", got)
	}
}
