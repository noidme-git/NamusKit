package index_test

import (
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/search/index"
)

// expiration is a listing's expiration tag (NIP-40), at t.
func expiration(t time.Time) []string {
	return []string{"expiration", strconv.FormatInt(t.Unix(), 10)}
}

func TestAListingExpiresAtItsTimeOnTheClock(t *testing.T) {
	w := newWorld(t)
	for _, put := range []struct {
		n       int
		expires time.Duration
	}{{1, 30 * day}, {2, 10 * day}, {3, 20 * day}} {
		if got := w.put(listing(put.n, "drill", expiration(start.Add(put.expires)))); got != index.Added {
			t.Fatalf("Put(%d) = %q, want %q", put.n, got, index.Added)
		}
	}
	w.put(listing(4, "drill"))
	steps := []struct {
		name string
		at   time.Duration // after start
		want []int
	}{
		{"before any expires", 10*day - time.Second, []int{1, 2, 3, 4}},
		{"at the first expiration", 10 * day, []int{1, 3, 4}},
		{"between two", 15 * day, []int{1, 3, 4}},
		{"just after the second", 20*day + time.Second, []int{1, 4}},
		{"at the last", 30 * day, []int{4}},
		{"long after", 400 * day, []int{4}},
	}
	for _, step := range steps {
		w.clock.Advance(start.Add(step.at).Sub(w.clock.Now()))
		if got := w.search(text("drill")); !slices.Equal(got, step.want) {
			t.Errorf("%s: Search = %v, want %v", step.name, got, step.want)
		}
	}
}

func TestAListingPutAfterItsExpirationIsNotTaken(t *testing.T) {
	w := newWorld(t)
	w.clock.Advance(day)
	tests := []struct {
		name    string
		n       int
		expires time.Time
		want    index.Outcome
	}{
		{"expired a second ago", 1, start.Add(day - time.Second), index.Expired},
		{"expiring now", 2, start.Add(day), index.Expired},
		{"expiring in a second", 3, start.Add(day + time.Second), index.Added},
	}
	for _, test := range tests {
		if got := w.put(listing(test.n, "drill", expiration(test.expires))); got != test.want {
			t.Errorf("%s: Put = %q, want %q", test.name, got, test.want)
		}
	}
	if got := w.search(text("drill")); !slices.Equal(got, []int{3}) {
		t.Errorf("Search = %v, want [3]", got)
	}
}
