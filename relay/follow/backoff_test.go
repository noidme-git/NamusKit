package follow_test

import (
	"bytes"
	"cmp"
	"context"
	"errors"
	"io"
	"iter"
	"math"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// errDropped is a connection the test drops.
var errDropped = errors.New("the connection dropped")

// fixed is randomness that gives the byte given, over and over.
func fixed(b byte) io.Reader {
	return bytes.NewReader(bytes.Repeat([]byte{b}, 4096))
}

func TestScriptedDisconnectsGiveTheExpectedWaits(t *testing.T) {
	capped := follow.Backoff{Initial: time.Second, Max: 5 * time.Second, Multiplier: 2, Jitter: 0.5}
	tests := []struct {
		name    string
		backoff follow.Backoff
		random  io.Reader
		// want is the wait after each of five failures in a row, then after a live read that lasted the longest
		// wait drops.
		want []time.Duration
	}{
		{"the default, none of it drawn away", follow.Backoff{}, fixed(0),
			[]time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 8 * time.Second, 16 * time.Second,
				time.Second}},
		{"capped, none of it drawn away", capped, fixed(0),
			[]time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 5 * time.Second, 5 * time.Second,
				time.Second}},
		{"capped, all the jitter drawn away", capped, fixed(0xff),
			[]time.Duration{500 * time.Millisecond, time.Second, 2 * time.Second, 2500 * time.Millisecond,
				2500 * time.Millisecond, 500 * time.Millisecond}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock := newWatchedClock()
			source := fake(event(1, note, at(-100)))
			source.Fail(errDropped, errDropped, errDropped, errDropped, errDropped)
			r := run(t, source, kinds(note), follow.Options{Backoff: test.backoff, Random: test.random, Clock: clock})
			for _, wait := range test.want[:5] {
				r.waitFor(t, follow.Reconnecting)
				clock.expectWait(t, wait)
			}
			r.waitFor(t, follow.Live)
			r.expect(t, 1)
			clock.Advance(cmp.Or(test.backoff.Max, follow.DefaultBackoff().Max))
			source.Drop(errDropped)
			r.waitFor(t, follow.Reconnecting)
			clock.expectWait(t, test.want[5])
			r.waitFor(t, follow.Live)
			source.Publish(event(2, note, at(0)))
			r.expect(t, 2)
			r.stop(t)
		})
	}
}

// liveThatBreaks is a relay that ends each live read once it's held, before the backfill beside it reads a page, as
// a relay that ends every live read right after its EOSE.
type liveThatBreaks struct {
	*followtest.Source
	broken chan struct{} // closed once the last live read held has broken
}

func (s *liveThatBreaks) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error],
	error) {
	if !live {
		select {
		case <-s.broken:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
		return s.Source.Events(ctx, f, false)
	}
	broken := make(chan struct{})
	s.broken = broken
	return func(yield func(nostr.Event, error) bool) {
		defer close(broken)
		yield(nostr.Event{}, errDropped)
	}, nil
}

func TestALiveReadThatEndsDuringTheBackfillDoesntStartTheWaitsAgain(t *testing.T) {
	clock := newWatchedClock()
	source := &liveThatBreaks{Source: fake(event(1, note, at(-100)))}
	r := run(t, source, kinds(note), follow.Options{Random: fixed(0), Clock: clock})
	r.expect(t, 1)
	for _, wait := range []time.Duration{time.Second, 2 * time.Second, 4 * time.Second} {
		for state := range r.states {
			if state == follow.Live {
				t.Fatal("the follower went live, though its live read ended before its backfill did")
			}
			if state == follow.Reconnecting {
				break
			}
		}
		clock.expectWait(t, wait)
	}
	r.stop(t)
}

func TestTheWaitsStartAgainOnceTheFollowerWasLiveForTheLongestWait(t *testing.T) {
	backoff := follow.Backoff{Initial: time.Second, Max: 5 * time.Second, Multiplier: 2}
	tests := []struct {
		name string
		live time.Duration // how long the follower is live before its live read drops
		want time.Duration // the wait after the drop
	}{
		{"live for less than the longest wait", 4 * time.Second, 4 * time.Second},
		{"live for the longest wait", 5 * time.Second, time.Second},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock := newWatchedClock()
			source := fake(event(1, note, at(-100)))
			source.Fail(errDropped, errDropped)
			r := run(t, source, kinds(note), follow.Options{Backoff: backoff, Random: fixed(0), Clock: clock})
			for _, wait := range []time.Duration{time.Second, 2 * time.Second} {
				r.waitFor(t, follow.Reconnecting)
				clock.expectWait(t, wait)
			}
			r.waitFor(t, follow.Live)
			r.expect(t, 1)
			clock.Advance(test.live)
			source.Drop(errDropped)
			r.waitFor(t, follow.Reconnecting)
			clock.expectWait(t, test.want)
			r.stop(t)
		})
	}
}

func TestAFollowerThatFallsBehindReadsAgainAndLosesNothing(t *testing.T) {
	clock := newWatchedClock()
	source := fake(event(1, note, at(-100)))
	r := runGated(t, source, kinds(note), follow.Options{Queue: 2, Random: fixed(0), Clock: clock})
	r.held(t, 1) // the backfill has read the stored events, and waits on the first
	// While the backfill waits on the first event, three arrive, one more than the queue holds.
	source.Publish(event(2, note, at(0)), event(3, note, at(0)), event(4, note, at(0)))
	source.Flush()
	r.open()
	r.expect(t, 1, 2, 3)
	r.waitFor(t, follow.Reconnecting)
	clock.expectWait(t, time.Second)
	r.expect(t, 4)
	r.waitFor(t, follow.Live)
	r.stop(t)
}

func TestAFollowerWhoseHandleIsSlowerThanTheEventsFallsBehindAndReadsAgain(t *testing.T) {
	clock := newWatchedClock()
	source := fake()
	var log lines
	r := runGated(t, source, kinds(note), follow.Options{Queue: 2, Random: fixed(0), Clock: clock, Log: log.log})
	r.waitFor(t, follow.Live)
	source.Publish(event(1, note, at(0)))
	r.held(t, 1)
	// While handle holds the first event, three more arrive, one more than the queue holds.
	source.Publish(event(2, note, at(0)), event(3, note, at(0)), event(4, note, at(0)))
	source.Flush()
	r.open()
	r.expect(t, 1, 2, 3)
	r.waitFor(t, follow.Reconnecting)
	clock.expectWait(t, time.Second)
	r.expect(t, 4)
	r.waitFor(t, follow.Live)
	r.stop(t)
	if !log.holds("more events arrived than the queue holds") {
		t.Errorf("logged %q, want a line saying more events arrived than the queue holds", log.got)
	}
}

func TestNewRefusesABackoffOutOfRange(t *testing.T) {
	tests := []struct {
		name    string
		backoff follow.Backoff
	}{
		{"no first wait", follow.Backoff{Max: time.Second, Multiplier: 2}},
		{"a longest wait below the first", follow.Backoff{Initial: 2 * time.Second, Max: time.Second, Multiplier: 2}},
		{"a multiplier below one", follow.Backoff{Initial: time.Second, Max: time.Minute, Multiplier: 0.5}},
		{"a multiplier that isn't a number", follow.Backoff{Initial: time.Second, Max: time.Minute,
			Multiplier: math.NaN()}},
		{"a jitter below zero", follow.Backoff{Initial: time.Second, Max: time.Minute, Multiplier: 2, Jitter: -0.1}},
		{"a jitter above one", follow.Backoff{Initial: time.Second, Max: time.Minute, Multiplier: 2, Jitter: 1.5}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := follow.New(fake(), nostr.Filter{}, follow.Options{Backoff: test.backoff})
			if !errors.Is(err, follow.ErrOptions) {
				t.Errorf("New returned %v, want ErrOptions", err)
			}
		})
	}
}

// TestTheLogHoldsFailuresAndNoEvent: a follower logs what goes wrong, here a read that failed, which it reads again,
// and nothing of the work that goes right: it tells its states to OnState, and the events it reads to handle, so a
// program counts them as it chooses. No line holds an event, its ID, its contents or its author.
func TestTheLogHoldsFailuresAndNoEvent(t *testing.T) {
	clock := newWatchedClock()
	secret := event(1, note, at(-100))
	secret.Content = "words only its author and reader should see"
	source := fake(secret)
	source.Fail(errDropped)
	var log lines
	r := run(t, source, kinds(note), follow.Options{Random: fixed(0), Clock: clock, Log: log.log})
	r.waitFor(t, follow.Reconnecting)
	clock.expectWait(t, time.Second)
	r.waitFor(t, follow.Live)
	r.expect(t, 1)
	r.stop(t)
	if len(log.got) != 1 || !log.holds("reading again in 1s") {
		t.Errorf("logged %q; want one line, saying the follower reads again in 1s, and none for its states or "+
			"its backfill", log.got)
	}
	for _, secretText := range []string{secret.ID, secret.Content, secret.PubKey} {
		if log.holds(secretText) {
			t.Errorf("the log holds an event's ID, contents or author: %q", log.got)
		}
	}
}
