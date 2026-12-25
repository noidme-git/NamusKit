package main

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestATakeThatFailsLeavesTheRestOfTheDueWrapsHeld: when taking one of the wraps due fails with an error trying again
// may mend, retake returns it and holds that wrap again, with every due wrap after it, before those due later, so the
// next retake takes each of them; the wraps taken before it stay taken.
func TestATakeThatFailsLeavesTheRestOfTheDueWrapsHeld(t *testing.T) {
	errAgain := errors.New("a store failed")
	tests := []struct {
		name  string
		fails string   // the wrap whose take fails
		taken []string // the wraps taken before it
		held  []string // the wraps due that the queue holds afterwards, in order
	}{
		{"the first", "a", nil, []string{"a", "b", "c"}},
		{"the second", "b", []string{"a"}, []string{"b", "c"}},
		{"the last", "c", []string{"a", "b"}, []string{"c"}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			clock := testkit.NewManualClock(start)
			var queue later
			for _, id := range []string{"a", "b", "c"} {
				queue.put(nostr.Event{ID: id}, start.Add(-time.Minute))
			}
			queue.put(nostr.Event{ID: "d"}, start.Add(time.Hour))
			var taken []string
			err := queue.retake(context.Background(), clock, func(_ context.Context, wrap nostr.Event) error {
				if wrap.ID == tc.fails {
					return errAgain
				}
				taken = append(taken, wrap.ID)
				return nil
			})
			if !errors.Is(err, errAgain) {
				t.Fatalf("retake = %v, want the take's error", err)
			}
			if !slices.Equal(taken, tc.taken) {
				t.Errorf("taken %v before the failure, want %v", taken, tc.taken)
			}
			due, next, _ := queue.due(clock.Now())
			var held []string
			for _, wrap := range due {
				held = append(held, wrap.ID)
			}
			if !slices.Equal(held, tc.held) || !next.Equal(start.Add(time.Hour)) {
				t.Errorf("the queue holds %v due, the next at %v; want %v, then d's hour", held, next, tc.held)
			}
		})
	}
}
