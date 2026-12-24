package contracttest_test

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
)

var _ contract.KnownKeys = (*contracttest.KnownKeys)(nil)

func TestKnownKeysKnowsWhatItWasTold(t *testing.T) {
	start := time.Date(2026, 12, 24, 10, 0, 0, 0, time.UTC)
	seller := "5e" + zeros(62)
	stranger := "57" + zeros(62)
	visitor := "71" + zeros(62)
	var calls contracttest.Calls
	known := &contracttest.KnownKeys{Calls: &calls}
	known.Know(seller, time.Time{})
	known.Know(visitor, start.Add(time.Hour))

	tests := []struct {
		name string
		key  string
		now  time.Time
		want bool
	}{
		{"a key it was told of, for good", seller, start, true},
		{"the same key a year on", seller, start.AddDate(1, 0, 0), true},
		{"a key it was never told of", stranger, start, false},
		{"a key known for an hour, within it", visitor, start.Add(59 * time.Minute), true},
		{"the same key at the hour's end", visitor, start.Add(time.Hour), false},
		{"the same key after it", visitor, start.Add(2 * time.Hour), false},
	}
	for _, test := range tests {
		if got := known.IsKnown(test.key, test.now); got != test.want {
			t.Errorf("%s: %v, want %v", test.name, got, test.want)
		}
	}

	// Telling it again replaces the time it knows a key until.
	known.Know(visitor, start.Add(3*time.Hour))
	if !known.IsKnown(visitor, start.Add(2*time.Hour)) {
		t.Error("a key told of again isn't known for the new time")
	}

	asked := []string{seller, seller, stranger, visitor, visitor, visitor, visitor}
	if got := known.Asked(); !slices.Equal(got, asked) {
		t.Errorf("asked %v, want %v", got, asked)
	}
	if got := len(calls.List()); got != len(asked) || calls.List()[0] != (contracttest.Call{Fake: "known-keys",
		Method: "IsKnown"}) {
		t.Errorf("calls %v", calls.List())
	}
}

func TestKnownKeysKnowsNoKeyAtFirst(t *testing.T) {
	var known contracttest.KnownKeys
	if known.IsKnown("5e"+zeros(62), time.Date(2026, 12, 24, 10, 0, 0, 0, time.UTC)) {
		t.Error("an empty fake knows a key")
	}
}
