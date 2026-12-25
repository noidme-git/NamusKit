package watch_test

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// quiet is the quiet period of the throttles below, as a device asks for it: 15 minutes.
const quiet = 15 * time.Minute

// buyer is another public key, whose listings the steps below give as theirs where a step says so.
var buyer = strings.Repeat("6", 64)

// listingAt is the address of a listing of kind 30402 by seller, with d.
func listingAt(d string) nostr.Address {
	return listingBy(seller, d)
}

// listingBy is the address of a listing of kind 30402 by author, with d.
func listingBy(author, d string) nostr.Address {
	return nostr.Address{Kind: 30402, PubKey: author, Identifier: d}
}

// step is one thing a matcher does with a watch's throttle, at a time after now, and what the throttle must answer.
// A step adds a version of a listing that matched the watch, removes listings, or asks for the alert due.
type step struct {
	at       time.Duration // when, after now
	add      string        // the d of a listing that matched the watch, or
	by       string        // the author of the listing added, or seller when it's empty
	age      time.Duration // how long before it was first added the listing was published; 0 for then
	undated  bool          // whether the listing added gives no published_at
	made     time.Duration // when the version added was made, its created_at, after now; 0 for when it was added
	ends     time.Duration // when the listing added ends (NIP-40), after now; 0 for never
	remove   string        // the d of a listing deleted or taken down, every version of it, or
	upTo     time.Duration // with remove, only its versions made up to this, after now; 0 for every version
	removeID string        // the ID of a version deleted or taken down, as versionID gives it, or
	removeBy string        // an author all of whose listings are taken down, or
	due      bool          // whether the matcher asks for the alert due
	want     int           // how many listings the alert sent then counts; 0 for no alert
	next     time.Duration // when the next alert is due once the step is done, after now; 0 for none
}

// versionID is the ID the steps give the version of the listing d that is added the nth time: a version's event ID,
// in the tests' own form.
func versionID(d string, n int) string {
	return fmt.Sprintf("%s/%d", d, n)
}

// run takes throttle through steps, checking each one's alert and when the next is due. A listing added again is a
// new version of it, as when its seller edits it, which keeps the published_at its first version gave, as a relay
// keeps it.
func run(t *testing.T, throttle *watch.Throttle, steps []step) {
	t.Helper()
	published := make(map[string]time.Time) // each listing's published_at, as its first version gave it
	added := make(map[string]int)           // how many times each listing was added
	for index, step := range steps {
		at := now.Add(step.at)
		got := 0
		switch {
		case step.add != "":
			if _, isKnown := published[step.add]; !isKnown {
				published[step.add] = at.Add(-step.age)
			}
			author := step.by
			if author == "" {
				author = seller
			}
			l := nip99.Listing{Address: listingBy(author, step.add), Published: published[step.add]}
			if step.undated {
				l.Published = time.Time{}
			}
			added[step.add]++
			version := watch.Version{ID: versionID(step.add, added[step.add]), CreatedAt: at}
			if step.made != 0 {
				version.CreatedAt = now.Add(step.made)
			}
			if step.ends != 0 {
				version.Ends = now.Add(step.ends)
			}
			got = throttle.Add(at, l, version)
		case step.remove != "":
			throttle.Remove(func(listing nostr.Address, v watch.Version) bool {
				return listing == listingAt(step.remove) && (step.upTo == 0 || !v.CreatedAt.After(now.Add(step.upTo)))
			})
		case step.removeID != "":
			throttle.Remove(func(_ nostr.Address, v watch.Version) bool { return v.ID == step.removeID })
		case step.removeBy != "":
			throttle.Remove(func(listing nostr.Address, _ watch.Version) bool { return listing.PubKey == step.removeBy })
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
		pace   watch.Pace // what the throttle carries on from; the zero Pace counts everything, and has no alert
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
			name:   "a listing published at or before the time the throttle counts from is new to no one",
			period: quiet,
			pace:   watch.Pace{Since: now.Add(-time.Minute)},
			steps: []step{
				{at: 0, add: "long-ago", age: time.Hour},
				{at: 0, add: "at-that-time", age: time.Minute},
				{at: time.Second, add: "after-it", age: time.Second / 2, want: 1},
			},
		},
		{
			name:   "the time the throttle counts from holds back no alert: the first new listing sends at once",
			period: quiet,
			pace:   watch.Pace{Since: now},
			steps: []step{
				{at: time.Minute, add: "a", want: 1},
				{at: 2 * time.Minute, add: "b", next: time.Minute + quiet},
				{at: time.Minute + quiet, due: true, want: 1},
			},
		},
		{
			name: "a pace's last alert, as of a run before, holds the next until its quiet period ends, and counts only " +
				"what was published after it",
			period: quiet,
			pace:   watch.Pace{Since: now.Add(-time.Hour), Last: now.Add(-5 * time.Minute)},
			steps: []step{
				{at: 0, add: "before-it", age: 6 * time.Minute},
				{at: 0, add: "at-it", age: 5 * time.Minute},
				{at: time.Minute, add: "after-it", age: 4 * time.Minute, next: 10 * time.Minute},
				{at: 2 * time.Minute, add: "new", next: 10 * time.Minute},
				{at: 10*time.Minute - time.Second, due: true, next: 10 * time.Minute},
				{at: 10 * time.Minute, due: true, want: 2},
				{at: 11 * time.Minute, add: "next", next: 25 * time.Minute},
			},
		},
		{
			name:   "a pace whose last alert's quiet period has run sends the next new listing at once",
			period: quiet,
			pace:   watch.Pace{Since: now.Add(-time.Hour), Last: now.Add(-quiet)},
			steps: []step{
				{at: 0, add: "a", age: time.Minute, want: 1},
				{at: time.Minute, add: "b", next: quiet},
			},
		},
		{
			name:   "an undated listing counts as published when it matches, so after the time counted from",
			period: quiet,
			pace:   watch.Pace{Since: now.Add(time.Minute)},
			steps: []step{
				{at: 2 * time.Minute, add: "undated", undated: true, want: 1},
			},
		},
		{
			name:   "a deletion by ID removes the version it names, and not the listing a newer version keeps",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: 2 * time.Minute, add: "b", next: quiet},
				{at: 3 * time.Minute, removeID: versionID("b", 1), next: quiet},
				{at: 4 * time.Minute, add: "c", next: quiet},
				{at: 5 * time.Minute, removeID: versionID("c", 1), next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "removing the versions made up to a time keeps a version made after it",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: 2 * time.Minute, remove: "b", upTo: time.Minute},
				{at: 3 * time.Minute, add: "c", next: quiet},
				{at: 4 * time.Minute, remove: "c", upTo: 3*time.Minute - time.Second, next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "an author's takedown removes every listing of theirs counted, and no one else's",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", next: quiet},
				{at: 2 * time.Minute, add: "c", by: buyer, next: quiet},
				{at: 3 * time.Minute, add: "d", next: quiet},
				{at: 4 * time.Minute, removeBy: seller, next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "a version older than the one counted, as a backfill gives them newest first, changes nothing",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: 2 * time.Minute, add: "b", next: quiet},
				{at: 3 * time.Minute, add: "b", made: time.Minute, ends: 4 * time.Minute, next: quiet},
				{at: 4 * time.Minute, removeID: versionID("b", 2), next: quiet},
				{at: quiet, due: true, want: 1},
			},
		},
		{
			name:   "of two versions made in one second, the one with the lower ID is the listing's, as NIP-01 says",
			period: quiet,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: time.Minute, add: "b", made: time.Minute, next: quiet},
				{at: 2 * time.Minute, add: "b", made: time.Minute, next: quiet},
				{at: 3 * time.Minute, removeID: versionID("b", 2), next: quiet},
				{at: 4 * time.Minute, removeID: versionID("b", 1)},
				{at: quiet, due: true},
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
			run(t, watch.NewThrottle(test.period, 8, test.pace), test.steps)
		})
	}
}

// A throttle counts the listings past the most it tells apart too, but can't tell when one of those comes again or
// is removed, so the alert may count one more than once: the price of a bound on what one watch holds.
func TestThrottleCountsPastTheMostItTellsApart(t *testing.T) {
	run(t, watch.NewThrottle(quiet, 2, watch.Pace{}), []step{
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
