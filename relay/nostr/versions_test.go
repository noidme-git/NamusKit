package nostr_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestAVersionReplacesTheOnesBeforeIt(t *testing.T) {
	low, high := strings.Repeat("1", 64), strings.Repeat("e", 64)
	tests := []struct {
		name      string
		createdAt int64
		id        string
		than      int64  // when the kept version was made
		thanID    string // and its ID
		want      bool
	}{
		{"made a second later", 101, high, 100, low, true},
		{"made a second earlier", 99, low, 100, high, false},
		{"made in the same second, with the lower ID", 100, low, 100, high, true},
		{"made in the same second, with the higher ID", 100, high, 100, low, false},
		{"the kept version itself", 100, low, 100, low, false},
		{"made in the second a deletion removed the address in", 100, low, 100, "", false},
		{"made a second after it", 101, low, 100, "", true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			e := nostr.Event{ID: test.id, CreatedAt: test.createdAt, Kind: 30402}
			if got := e.Replaces(test.than, test.thanID); got != test.want {
				t.Errorf("Replaces(%d, %q) = %v, want %v", test.than, test.thanID, got, test.want)
			}
		})
	}
}
