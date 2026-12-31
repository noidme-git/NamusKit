package follow_test

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is the time the tests' clocks start at.
func start() time.Time {
	return time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
}

// at is the date seconds after the tests' start, in seconds since 1970 began, as an event gives its created_at.
func at(seconds int64) int64 {
	return start().Unix() + seconds
}

// The kinds the tests follow.
const (
	note     nostr.Kind = 1
	giftWrap nostr.Kind = 1059
)

// event is a test event of the kind given, made at createdAt: its ID is n in 64 hex digits, so IDs sort as their
// numbers do. Nothing here checks signatures, so it carries none that verifies.
func event(n int, kind nostr.Kind, createdAt int64) nostr.Event {
	return nostr.Event{ID: fmt.Sprintf("%064x", n), PubKey: strings.Repeat("a", 64), CreatedAt: createdAt, Kind: kind,
		Tags: [][]string{}, Sig: strings.Repeat("0", 128)}
}

// watchedClock is a ManualClock that tells the test of each wait the follower starts on it, so the test moves the
// clock on only once the follower is waiting, and sees how long each wait is.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

func newWatchedClock() watchedClock {
	return watchedClock{testkit.NewManualClock(start()), make(chan time.Duration, 64)}
}

// After starts the wait, then tells the test of it, so the test's Advance never comes before the wait it moves on.
func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// expectWait takes the next wait the follower started, checks how long it is, and moves the clock on to its end.
func (c watchedClock) expectWait(t *testing.T, want time.Duration) {
	t.Helper()
	if got := <-c.waits; got != want {
		t.Fatalf("waits %v, want %v", got, want)
	}
	c.Advance(want)
}

// running is a follower running on its own goroutine: what it handed on, the states it entered and, once it has
// returned, its error.
type running struct {
	follower *follow.Follower
	handled  chan nostr.Event
	gated    chan struct{}    // while it holds a signal, shut's, handle waits for open before it hands an event on
	holding  chan nostr.Event // the event handle waits with, while gated
	states   chan follow.State
	done     chan struct{} // closed once Run has returned
	err      error         // what Run returned, once done is closed
	cancel   context.CancelFunc
}

// run makes a follower of source with filter and opts and runs it until the test ends, handing each event on to
// the test. It gives the follower a watched clock when opts has none, and takes its states.
func run(t *testing.T, source follow.Source, filter nostr.Filter, opts follow.Options) *running {
	t.Helper()
	return started(t, source, filter, opts, false)
}

// runGated runs a follower as run does, with handle waiting from the first event until the test calls open.
func runGated(t *testing.T, source follow.Source, filter nostr.Filter, opts follow.Options) *running {
	t.Helper()
	return started(t, source, filter, opts, true)
}

// started runs a follower as run does, with handle gated from the first event when gated is true.
func started(t *testing.T, source follow.Source, filter nostr.Filter, opts follow.Options, gated bool) *running {
	t.Helper()
	if opts.Clock == nil {
		opts.Clock = newWatchedClock()
	}
	r := &running{handled: make(chan nostr.Event, 256), gated: make(chan struct{}, 1),
		holding: make(chan nostr.Event, 1), states: make(chan follow.State, 256), done: make(chan struct{})}
	if gated {
		r.gated <- struct{}{}
	}
	opts.OnState = func(s follow.State) { r.states <- s }
	follower, err := follow.New(source, filter, opts)
	if err != nil {
		t.Fatal(err)
	}
	r.follower = follower
	ctx, cancel := context.WithCancel(context.Background())
	r.cancel = cancel
	go func() {
		defer close(r.done)
		r.err = follower.Run(ctx, func(e nostr.Event) error {
			select {
			case r.gated <- struct{}{}:
			default:
				r.holding <- e
				r.gated <- struct{}{}
			}
			<-r.gated
			r.handled <- e
			return nil
		})
	}()
	t.Cleanup(func() {
		cancel()
		<-r.done
	})
	return r
}

// held waits until handle waits with an event, while gated, and checks it's the event of id.
func (r *running) held(t *testing.T, id int) {
	t.Helper()
	if got := <-r.holding; got.ID != event(id, 0, 0).ID {
		t.Fatalf("handle holds %v, want %d", numbers([]string{got.ID}), id)
	}
}

// shut has handle hold the next event it's given, and wait for open. Once it holds that one (held), the follower has
// done all it does for the events before it. A test shuts it once it has taken every event handed on.
func (r *running) shut() {
	r.gated <- struct{}{}
}

// open lets handle hand events on again.
func (r *running) open() {
	<-r.gated
}

// waitFor takes the follower's states until it enters want.
func (r *running) waitFor(t *testing.T, want follow.State) {
	t.Helper()
	for state := range r.states {
		if state == want {
			return
		}
	}
}

// expect takes the next events the follower hands on, as many as the IDs given, and checks they're the events of
// those IDs, in that order.
func (r *running) expect(t *testing.T, ids ...int) {
	t.Helper()
	var got []string
	for range ids {
		got = append(got, (<-r.handled).ID)
	}
	var want []string
	for _, id := range ids {
		want = append(want, event(id, 0, 0).ID)
	}
	if !slices.Equal(got, want) {
		t.Fatalf("handed on %v\nwant %v", numbers(got), ids)
	}
}

// stop cancels the follower and checks Run returns the context's error.
func (r *running) stop(t *testing.T) {
	t.Helper()
	r.cancel()
	<-r.done
	if !errors.Is(r.err, context.Canceled) {
		t.Fatalf("Run returned %v, want context.Canceled", r.err)
	}
}

// wait waits for Run to return, and gives its error.
func (r *running) wait() error {
	<-r.done
	return r.err
}

// numbers gives test events' IDs as the numbers they were made from.
func numbers(ids []string) []int {
	var out []int
	for _, id := range ids {
		var n int
		fmt.Sscanf(id, "%x", &n)
		out = append(out, n)
	}
	return out
}

// kinds is a filter of the kinds given.
func kinds(k ...nostr.Kind) nostr.Filter {
	return nostr.Filter{Kinds: k}
}

// fake is a scripted source with events stored on it.
func fake(stored ...nostr.Event) *followtest.Source {
	source := followtest.NewSource()
	source.Store(stored...)
	return source
}
