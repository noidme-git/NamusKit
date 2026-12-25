package watch_test

import (
	"testing"
	"time"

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
// A step adds a listing that matched the watch, or asks for the alert due.
type step struct {
	at   time.Duration // when, after now
	add  string        // the d of a listing that matched the watch, or
	due  bool          // whether the matcher asks for the alert due
	want int           // how many listings the alert sent then counts; 0 for no alert
	next time.Duration // when the next alert is due once the step is done, after now; 0 for none
}

// run takes throttle through steps, checking each one's alert and when the next is due.
func run(t *testing.T, throttle *watch.Throttle, steps []step) {
	t.Helper()
	for index, step := range steps {
		at := now.Add(step.at)
		got := 0
		switch {
		case step.add != "":
			got = throttle.Add(at, listingAt(step.add))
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
			name:   "no quiet period sends each match at once",
			period: 0,
			steps: []step{
				{at: 0, add: "a", want: 1},
				{at: 0, add: "b", want: 1},
				{at: 0, due: true},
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
			run(t, watch.NewThrottle(test.period), test.steps)
		})
	}
}
