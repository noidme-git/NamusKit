package policy_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
)

func TestATallyCountsUntilItLapses(t *testing.T) {
	midnight := time.Date(2026, 12, 2, 0, 0, 0, 0, time.UTC)
	tests := []struct {
		name  string
		tally policy.Tally
		at    time.Time
		want  int
	}{
		{"none", policy.Tally{}, midnight, 0},
		{"a second before it lapses", policy.Tally{N: 3, Lapses: midnight}, midnight.Add(-time.Second), 3},
		{"as it lapses", policy.Tally{N: 3, Lapses: midnight}, midnight, 0},
		{"after it lapsed", policy.Tally{N: 3, Lapses: midnight}, midnight.Add(time.Hour), 0},
		{"one that never lapses", policy.Tally{N: 3}, midnight.Add(1000 * time.Hour), 3},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.tally.Count(test.at); got != test.want {
				t.Errorf("Count(%v) = %d, want %d", test.at, got, test.want)
			}
		})
	}
}
