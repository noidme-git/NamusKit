package follow

import (
	"context"
	"errors"
	"fmt"
	"iter"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Source is a relay a follower reads.
type Source interface {
	// Events reads the events f matches. It returns once the relay holds the read, or with the error that stopped
	// it. The sequence then gives the events one by one and, when the read breaks (a dropped connection, the relay
	// closing the read, ctx ending), an error, once, as its last item.
	//
	// A stored read (live false) gives the events stored on the relay with created_at from f's since to its until,
	// both included, newest first, and ends after the last one. When f's limit cuts it short, the events it gives are
	// the newest the relay holds. A live read (live true) gives only the events that arrive after it's held, in the
	// order they arrive, never a stored one, and ends only with an error. Either gives events as the relay verified
	// them: a follower doesn't check signatures.
	//
	// The sequence is ranged once, and what it holds is let go when the range ends or ctx does.
	Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error)
}

// Clock is the time a follower dates and waits by.
type Clock interface {
	// Now is the clock's time.
	Now() time.Time
	// After returns a channel that receives the clock's time once d has passed.
	After(d time.Duration) <-chan time.Time
}

// systemClock is the computer's own clock.
type systemClock struct{}

func (systemClock) Now() time.Time                         { return time.Now() }
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }

// State is what a follower is doing.
type State int

const (
	// Stopped is a follower whose Run isn't running.
	Stopped State = iota
	// Backfilling is a follower reading the stored events.
	Backfilling
	// Live is a follower handing on the events as they arrive.
	Live
)

// String names the state.
func (s State) String() string {
	switch s {
	case Stopped:
		return "stopped"
	case Backfilling:
		return "backfilling"
	case Live:
		return "live"
	}
	return "an unknown state"
}

// Mode is which events a follower reads: those the relay holds, those that arrive, or both.
type Mode int

const (
	// BackfillThenLive reads the stored events, then follows those that arrive, until Run's context ends.
	BackfillThenLive Mode = iota
	// BackfillOnly reads the stored events, and Run returns once it has.
	BackfillOnly
	// LiveOnly follows the events that arrive from when Run starts, and reads no stored one.
	LiveOnly
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrNoSource is a follower made with no source.
	ErrNoSource Error = "follow: no source"
	// ErrFilter is a filter no follower reads: one with a limit, which the follower sets for each read, or a search,
	// which a relay answers once and never live; or, for a follower that reads live, one with an until, after which
	// no event arrives.
	ErrFilter Error = "follow: a filter with a limit, a search, or an until to read live"
	// ErrOptions is options no follower takes: an unknown mode, or a count below zero.
	ErrOptions Error = "follow: options out of range"
)

// The counts a follower keeps to when Options don't say.
const (
	// DefaultPage is how many events a follower asks for in each read of a backfill: 500, strfry's own default limit
	// on a read.
	DefaultPage = 500
	// DefaultQueue is how many arriving events a follower holds while it backfills.
	DefaultQueue = 1000
	// DefaultWindow is how many IDs of the events it handed on a follower remembers, to drop an event that comes
	// again.
	DefaultWindow = 100_000
)

// Options say how a follower reads, and what it takes from the program. The zero value backfills, then follows
// live, with the defaults each option names.
type Options struct {
	// Mode is which events the follower reads; the zero value backfills, then follows live.
	Mode Mode
	// Page is how many events the follower asks for in each read of a backfill; zero means DefaultPage. Keep it at
	// most the relay's limit on a read, so a second that holds a whole page is noticed and logged: the follower reads
	// such a second only as far as one page.
	Page int
	// Queue is how many arriving events the follower holds while it backfills; zero means DefaultQueue.
	Queue int
	// Clock is the time the follower dates and waits by; nil means the system's.
	Clock Clock
	// OnState, when set, is told each state the follower enters, on Run's goroutine, so it must return at once.
	OnState func(State)
	// Log takes a line for each thing the follower does that its operator may want to know: its states, its
	// backfills' counts and its failures; nil means none. A line never holds an event, or its ID.
	Log func(line string)
}

// Follower reads one filter's events from a source. Make one with New.
type Follower struct {
	source  Source
	filter  nostr.Filter
	mode    Mode
	page    int
	queue   int
	clock   Clock
	onState func(State)
	log     func(line string)

	seen *window // the IDs of the last events handed on; Run's goroutine alone uses it
}

// New makes a follower of the events filter matches on source. It returns ErrNoSource without a source, ErrFilter
// for a filter no follower reads, and ErrOptions for options out of range.
func New(source Source, filter nostr.Filter, opts Options) (*Follower, error) {
	switch {
	case source == nil:
		return nil, ErrNoSource
	case filter.Limit != nil || filter.Search != nil || filter.Until != nil && opts.Mode != BackfillOnly:
		return nil, ErrFilter
	case opts.Mode < BackfillThenLive || opts.Mode > LiveOnly || opts.Page < 0 || opts.Queue < 0:
		return nil, ErrOptions
	}
	if opts.Page == 0 {
		opts.Page = DefaultPage
	}
	if opts.Queue == 0 {
		opts.Queue = DefaultQueue
	}
	if opts.Clock == nil {
		opts.Clock = systemClock{}
	}
	return &Follower{source: source, filter: filter, mode: opts.Mode, page: opts.Page, queue: opts.Queue,
		clock: opts.Clock, onState: opts.OnState, log: opts.Log, seen: newWindow(DefaultWindow)}, nil
}

// Run reads the source and hands each event the filter matches on to handle, until ctx ends, when it returns ctx's
// error, or, for a follower that backfills only, until it has read the stored events, when it returns nil. It
// returns the first error handle returns, as it is, and hands nothing on after it.
func (f *Follower) Run(ctx context.Context, handle func(nostr.Event) error) error {
	defer f.enter(Stopped)
	err := f.cycle(ctx, handle)
	if ctx.Err() != nil {
		return ctx.Err()
	}
	if refused, isRefusal := errors.AsType[handleError](err); isRefusal {
		return refused.err
	}
	return err
}

// handleError is an error handle returned, which ends Run.
type handleError struct {
	err error
}

func (e handleError) Error() string { return e.err.Error() }

// cycle opens the live read, backfills, then hands on the events that arrive, until a read breaks.
func (f *Follower) cycle(ctx context.Context, handle func(nostr.Event) error) error {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	var arrivals *queue
	if f.mode != BackfillOnly {
		events, err := f.source.Events(ctx, f.filter, true)
		if err != nil {
			return err
		}
		arrivals = hold(events, f.queue)
		defer arrivals.let(cancel)
	}
	if f.mode != LiveOnly {
		f.enter(Backfilling)
		if err := f.backfill(ctx, handle); err != nil {
			return err
		}
	}
	if arrivals == nil {
		return nil
	}
	f.enter(Live)
	for e := range arrivals.items {
		if !f.filter.Matches(e) {
			continue
		}
		if err := f.handOn(e, handle); err != nil {
			return err
		}
	}
	return arrivals.end
}

// backfill hands on the stored events the filter matches, from the newest back, by pages. Each page asks for the
// events made at or before the oldest second of the page before it, so the events of a second a page's edge cuts
// through come again in the next page, which drops those handed on already. A page all of whose events are of the
// second it starts from has read that second as far as the relay gives it, and the next starts a second before. The
// pages end with one that gives no event, or at the filter's since.
func (f *Follower) backfill(ctx context.Context, handle func(nostr.Event) error) error {
	until, floor := f.filter.Until, f.filter.Since
	reads, count := 0, 0
	for {
		page := f.filter
		limit := int64(f.page)
		page.Until, page.Limit = until, &limit
		events, err := f.source.Events(ctx, page, false)
		if err != nil {
			return err
		}
		reads++
		given, oldest := 0, int64(0)
		for e, err := range events {
			if err != nil {
				return err
			}
			if !page.Matches(e) {
				continue
			}
			if given == 0 || e.CreatedAt < oldest {
				oldest = e.CreatedAt
			}
			given++
			if err := f.handOn(e, handle); err != nil {
				return err
			}
		}
		count += given
		if given == 0 {
			break
		}
		next := oldest
		if until != nil && oldest >= *until {
			if given >= f.page {
				f.logf("follow: a second held a whole page of %d events, and was read only that far: raise the page", given)
			}
			next = *until - 1
		}
		if next < 0 || floor != nil && next < *floor {
			break
		}
		until = &next
	}
	f.logf("follow: backfilled %d events in %d reads", count, reads)
	return nil
}

// handOn hands e on to handle, unless it handed it on already while the window remembers its ID. It remembers the
// ID once handle has returned without an error.
func (f *Follower) handOn(e nostr.Event, handle func(nostr.Event) error) error {
	if f.seen.holds(e.ID) {
		return nil
	}
	if err := handle(e); err != nil {
		return handleError{err}
	}
	f.seen.remember(e.ID)
	return nil
}

// logf writes a line to the log, when there is one.
func (f *Follower) logf(format string, values ...any) {
	if f.log != nil {
		f.log(fmt.Sprintf(format, values...))
	}
}

// enter tells OnState of the state the follower enters.
func (f *Follower) enter(s State) {
	if f.onState != nil {
		f.onState(s)
	}
}

// errLiveEnded is a live read that ended without an error, which a Source's live read never does.
var errLiveEnded = errors.New("follow: the source ended a live read")

// ErrBehind is a follower that fell behind the events arriving: more arrived while it backfilled than Options.Queue
// holds.
var ErrBehind = errors.New("follow: more events arrived while backfilling than the queue holds")

// queue holds the events a live read gives, up to a count, until the follower takes them.
type queue struct {
	items chan nostr.Event
	end   error // why the read ended, set before items closes
}

// hold starts taking the events a live read gives into a queue of size.
func hold(events iter.Seq2[nostr.Event, error], size int) *queue {
	q := &queue{items: make(chan nostr.Event, size)}
	go func() {
		defer close(q.items)
		for e, err := range events {
			if err != nil {
				q.end = err
				return
			}
			select {
			case q.items <- e:
			default:
				q.end = ErrBehind
				return
			}
		}
		q.end = errLiveEnded
	}()
	return q
}

// let ends the live read with cancel, and waits until the queue has let it go.
func (q *queue) let(cancel context.CancelFunc) {
	cancel()
	for range q.items {
	}
}
