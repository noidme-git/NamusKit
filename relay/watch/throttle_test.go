package watch_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// quiet is the quiet period of the throttles below, as a device asks for it: 15 minutes.
const quiet = 15 * time.Minute

// listingAt is the address of a listing of kind 30402 by seller, with d.
func listingAt(d string) nostr.Address {
	return nostr.Address{Kind: 30402, PubKey: seller, Identifier: d}
}

// step is one thing a matcher does with a watch's throttle, at a time after now, and what the throttle must answer.
// A step adds a listing that matched the watch, removes one, or asks for the alert due.
type step struct {
	at      time.Duration // when, after now
	add     string        // the d of a listing that matched the watch, or
	age     time.Duration // how long before it was first added the listing was published; 0 for then
	undated bool          // whether the listing added gives no published_at
	ends    time.Duration // when the listing added ends (NIP-40), after now; 0 for never
	remove  string        // the d of a listing deleted or taken down, or
	due     bool          // whether the matcher asks for the alert due
	want    int           // how many listings the alert sent then counts; 0 for no alert
	next    time.Duration // when the next alert is due once the step is done, after now; 0 for none
}

// run takes throttle through steps, checking each one's alert and when the next is due. A listing added again is a
// new version of it, as when its seller edits it, which keeps the published_at its first version gave, as a relay
// keeps it.
func run(t *testing.T, throttle *watch.Throttle, steps []step) {
	t.Helper()
	published := make(map[string]time.Time) // each listing's published_at, as its first version gave it
	for index, step := range steps {
		at := now.Add(step.at)
		got := 0
		switch {
		case step.add != "":
			if _, isKnown := published[step.add]; !isKnown {
				published[step.add] = at.Add(-step.age)
			}
			l := nip99.Listing{Address: listingAt(step.add), Published: published[step.add]}
			if step.undated {
				l.Published = time.Time{}
			}
			ends := time.Time{}
			if step.ends != 0 {
				ends = now.Add(step.ends)
			}
			got = throttle.Add(at, l, ends)
		case step.remove != "":
			throttle.Remove(listingAt(step.remove))
		case step.due:
			got = throttle.Due(at)
		}
		if got != step.want {
			t.Errorf("step %d: an alert of %d listings, want %d", index, got, step.want)
		}
		next, isDue := throttle.Next()
		switch {
		case step.next == 0 && isDue:
			t.Errorf("step %d: Next() = %v, want none", index, next.Sub(now))
		case step.next != 0 && (!isDue || !next.Equal(now.Add(step.next))):
			t.Errorf("step %d: Next() = %v, %v, want %v", index, next.Sub(now), isDue, step.next)
		}
	}
}

func TestThrottle(t *testing.T) {
	tests := []struct {
		name   string
		period time.Duration
		steps  []step
	}{
		{
			name:   "three matches in a quiet period give one alert at once, then one with the others' count",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: 5 * time.Minute, add: "b", next: quiet},
				{at: 10 * time.Minute, add: "c", next: quiet},
				{at: quiet - time.Second, due: true, next: quiet},
				{at: quiet, due: true, want: 2},
			},
		},
		{
			name:   "the alert of the counted listings starts the next quiet period",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: quiet, due: true, want: 1},
				{at: quiet + time.Minute, add: "c", next: 2 * quiet},
				{at: 2 * quiet, due: true, want: 1},
			},
		},
		{
			name:   "a quiet period with nothing counted ends with no alert, and the next match sends at once",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: quiet, due: true},
				{at: quiet + time.Minute, add: "b", want: 1},
			},
		},
		{
			name:   "a match after the quiet period, before its alert was asked for, goes with the counted ones",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: quiet + time.Minute, add: "c", want: 2},
				{at: quiet + 2*time.Minute, add: "d", next: 2*quiet + time.Minute},
			},
		},
		{
			name:   "a listing counts once in an alert, however often it's published while the alert waits",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: 2 * time.Minute, add: "b", next: quiet},
				{at: 3 * time.Minute, add: "c", next: quiet},
				{at: quiet, due: true, want: 2},
			},
		},
		{
			name:   "a counted listing published again once the quiet period ends goes once in the alert it sends",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: quiet + time.Minute, add: "b", want: 1},
			},
		},
		{
			name:   "an edit of a listing that has alerted, as when its seller bumps it or marks it sold, alerts no more",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "a"},
				{at: quiet, due: true},
				{at: quiet + time.Minute, add: "a"},
			},
		},
		{
			name:   "an edit of a listing counted in an alert that has gone alerts no more",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: quiet, due: true, want: 1},
				{at: quiet + time.Minute, add: "b"},
				{at: 2 * quiet, due: true},
			},
		},
		{
			name:   "a listing first published after the last alert counts, whatever was edited meanwhile",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "a"},
				{at: 2 * time.Minute, add: "b", next: quiet},
				{at: 3 * time.Minute, add: "a", next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "a listing published by the last alert, matching only after it, is left to the device's search",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "late", age: 2 * time.Minute},
				{at: 2 * time.Minute, add: "same-second", age: 2 * time.Minute},
				{at: quiet, due: true},
			},
		},
		{
			name:   "before the first alert, a listing counts however long ago it was published",
			period: quiet,
			steps: []step{
				{at: 0, add: "old", age: 365 * day, want: 1},
			},
		},
		{
			name:   "a listing that gives no published_at counts as published when it matches",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "undated", undated: true, next: quiet},
				{at: 2 * time.Minute, add: "undated", undated: true, next: quiet},
				{at: quiet, due: true, want: 1},
				{at: quiet + time.Minute, add: "undated", undated: true, next: 2 * quiet},
				{at: 2 * quiet, due: true, want: 1},
			},
		},
		{
			name:   "a listing removed while its alert waits isn't counted",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: 2 * time.Minute, add: "c", next: quiet},
				{at: 3 * time.Minute, remove: "b", next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "an alert whose every listing was removed isn't sent, and the next match sends at once",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: 2 * time.Minute, remove: "b"},
				{at: quiet, due: true},
				{at: quiet + time.Minute, add: "c", want: 1},
			},
		},
		{
			name:   "removing a listing that isn't counted changes nothing",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, remove: "a"},
				{at: 2 * time.Minute, add: "b", next: quiet},
				{at: 3 * time.Minute, remove: "c", next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "a listing that ends before its alert goes isn't counted, and one that ends as it goes is",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", ends: quiet - time.Second, next: quiet},
				{at: 2 * time.Minute, add: "c", ends: quiet, next: quiet},
				{at: 3 * time.Minute, add: "d", ends: quiet + time.Second, next: quiet},
				{at: quiet, due: true, want: 2},
			},
		},
		{
			name:   "an alert whose every listing has ended isn't sent, and the next match sends at once",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", ends: 2 * time.Minute, next: quiet},
				{at: quiet, due: true},
				{at: quiet + time.Minute, add: "c", want: 1},
			},
		},
		{
			name:   "a listing's newest version says when it ends",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "renewed", ends: 5 * time.Minute, next: quiet},
				{at: 2 * time.Minute, add: "renewed", ends: quiet + time.Hour, next: quiet},
				{at: 3 * time.Minute, add: "shortened", next: quiet},
				{at: 4 * time.Minute, add: "shortened", ends: 5 * time.Minute, next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "a listing that has ended when it matches never alerts",
			period: quiet,
			steps: []step{
				{at: time.Minute, add: "a", ends: time.Minute - time.Second},
				{at: 2 * time.Minute, add: "b", want: 1},
				{at: 3 * time.Minute, add: "c", next: 2*time.Minute + quiet},
				{at: 4 * time.Minute, add: "c", ends: 3 * time.Minute},
				{at: 2*time.Minute + quiet, due: true},
			},
		},
		{
			name:   "no quiet period sends each new listing at once",
			period: 0,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Second, add: "b", want: 1},
				{at: 2 * time.Second, add: "c", want: 1},
				{at: 3 * time.Second, add: "b"},
				{at: 3 * time.Second, due: true},
			},
		},
		{
			name:   "a quiet period below zero is none",
			period: -quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Second, add: "b", want: 1},
			},
		},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			run(t, watch.NewThrottle(test.period, 8), test.steps)
		})
	}
}

// A throttle counts the listings past the most it tells apart too, but can't tell when one of those comes again or
// is removed, so the alert may count one more than once: the price of a bound on what one watch holds.
func TestThrottleCountsPastTheMostItTellsApart(t *testing.T) {
	run(t, watch.NewThrottle(quiet, 2), []step{
		{at: 0, add: "a", want: 1},
		{at: time.Minute, add: "b", next: quiet},
		{at: 2 * time.Minute, add: "c", next: quiet},
		{at: 3 * time.Minute, add: "d", next: quiet},
		{at: 4 * time.Minute, add: "d", next: quiet},
		{at: 5 * time.Minute, remove: "c", next: quiet},
		{at: 6 * time.Minute, remove: "d", next: quiet},
		{at: quiet, due: true, want: 3},
		{at: quiet + time.Minute, add: "e", next: 2 * quiet},
		{at: 2 * quiet, due: true, want: 1},
	})
}
