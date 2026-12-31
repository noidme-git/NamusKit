package main

import (
	"context"
	"errors"
	"math"
	"slices"
	"sync/atomic"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/doc"
	"github.com/noidme-git/NamusKit/relay/search/index"
)

// deletionKind is the kind of an author's request to delete events (NIP-09), which the relay follows beside the kinds
// it searches: every one its relay holds, as the k tag that would name the kinds it deletes is optional.
const deletionKind nostr.Kind = 5

// reconcileEvery is how often the relay checks what it serves against its relay's store, by ID: every few hours, as
// no event tells it of what's deleted on the relay's own machine, or pruned.
const reconcileEvery = 3 * time.Hour

// wholeBackfill is the follower's margin: so far that each read again after a failure reads every stored event, as a
// backfill at start does, whatever date window the relay keeps for the kinds it searches, so no listing that arrived
// while the follower read again is missed. Its window drops those it handed on already, and the index leaves those
// it holds unchanged.
const wholeBackfill = time.Duration(math.MaxInt64)

// failure is a fault the relay stops for.
type failure string

// Error renders the fault.
func (f failure) Error() string {
	return string(f)
}

const (
	// errFull is an index that filled before the relay's first backfill ended: the relay refuses to start, rather than
	// serve part of what its relay holds.
	errFull failure = "the index is full before the relay has read every listing its relay holds: give its profile " +
		"more docs"
	// errNoJSON is a source that gives events without their JSON (follow.RawSource), which the relay serves.
	errNoJSON failure = "a source of the relay's events that gives no event's JSON"
)

// mirror keeps the store as its relay holds the events. It follows the relay (package follow): its stored events
// first, from its scan, or from its socket where it has none, then those that arrive on its socket. It puts each event
// of a kind the relay searches into the store, with its JSON, unless the ban list bans it, and applies each request to
// delete. Every reconcileEvery, and on the moderation's order on the control socket, it reconciles the store with the
// relay; there, too, it evicts what the moderation names, and reports its health: ready once its first backfill has
// ended, and while it follows live. It counts what it does, never logs it.
type mirror struct {
	store    *store
	follower *follow.Follower
	banned   func() *bans.List // the ban list as it's loaded now, such as banfile.Reader's List
	clock    follow.Clock
	count    func(name string, n int)
	log      func(line string)

	state   atomic.Int32  // the follower's state, a follow.State
	live    chan struct{} // closed once the first backfill has ended
	started bool          // whether live is closed; the follower's goroutine alone uses it
}

// newMirror makes the mirror of s's kinds, and requests to delete, on live, the relay's socket, reading the relay's
// stored events from stored, its scan, or from live too when stored is nil; checking events against the list banned
// gives; on clock, which the follower dates and waits by and reconciles are timed on; counting under count, and logging
// what goes wrong to log. It refuses with errNoJSON a source that isn't a follow.RawSource, as the relay serves each
// event's JSON as its relay sent it.
func newMirror(s *store, live, stored follow.Source, banned func() *bans.List, clock follow.Clock,
	count func(name string, n int), log func(line string)) (*mirror, error) {
	for _, source := range []follow.Source{live, stored} {
		if _, isRaw := source.(follow.RawSource); source != nil && !isRaw {
			return nil, errNoJSON
		}
	}
	m := &mirror{store: s, banned: banned, clock: clock, count: count, log: log, live: make(chan struct{})}
	filter := nostr.Filter{Kinds: append(slices.Clone(s.kinds), deletionKind)}
	follower, err := follow.New(live, filter, follow.Options{Stored: stored, Margin: wholeBackfill, Clock: clock,
		OnState: m.enter, Log: log})
	if err != nil {
		return nil, err
	}
	m.follower = follower
	return m, nil
}

// run follows the relay until ctx ends, and returns ctx's error; or errFull, once the index fills before the first
// backfill has ended.
func (m *mirror) run(ctx context.Context) error {
	return m.follower.RunRaw(ctx, m.take)
}

// take takes e, an event the follower handed on: a request to delete is applied, and any other event, of a kind the
// relay searches, is put into the store unless the ban list bans it, at the clock's time. It counts what each did. It
// returns errFull for an event the index is too full for before the first backfill has ended, and nil for any other,
// so no event stops the follower.
func (m *mirror) take(e follow.Raw) error {
	if e.Kind == deletionKind {
		if m.store.delete(e.Event) == nil {
			m.count("deletions", 1)
		}
		return nil
	}
	if _, banned := m.banned().MatchEvent(e.Event, m.clock.Now()); banned {
		m.count("events.banned", 1)
		return nil
	}
	outcome, err := m.store.put(e)
	if skip, isSkip := errors.AsType[doc.Skip](err); isSkip {
		m.count("skipped."+string(skip.Reason), 1)
		return nil
	}
	m.count("put."+string(outcome), 1)
	if outcome == index.Full && !m.started {
		return errFull
	}
	return nil
}

// enter keeps s, the state the follower enters, and closes live once the first backfill has ended.
func (m *mirror) enter(s follow.State) {
	m.state.Store(int32(s))
	if s == follow.Live && !m.started {
		m.started = true
		close(m.live)
	}
}

// mux routes the control socket's ops the relay does: evict, reconcile and health.
func (m *mirror) mux() control.Mux {
	return control.Mux{Evicter: m, Reconciler: m, HealthReporter: m}
}

// Evict drops what e names from the store at once, for good, as the relay's moderation orders: events by ID, every
// version at an address and every event by a key; a blob's hash names nothing the relay keeps. It returns e's
// refusals, and drops nothing, for an eviction e's Validate refuses.
func (m *mirror) Evict(_ context.Context, e contract.Eviction) error {
	if err := e.Validate(); err != nil {
		return err
	}
	eviction := index.Eviction{IDs: e.IDs, Keys: e.Keys}
	for _, text := range e.Addresses {
		address, err := nostr.ParseAddress(text)
		if err != nil {
			return err
		}
		eviction.Addresses = append(eviction.Addresses, address)
	}
	m.store.evict(eviction)
	m.count("evictions", 1)
	return nil
}

// Reconcile checks every event the store serves against the relay's store, by ID, and forgets those the relay no
// longer holds; or returns the error of the read that failed, forgetting nothing.
func (m *mirror) Reconcile(ctx context.Context) error {
	gone, err := m.follower.Reconcile(ctx, m.store.ids())
	if err != nil {
		m.count("reconciles.failed", 1)
		return err
	}
	m.count("reconciles", 1)
	m.count("reconciled.forgotten", m.store.forget(gone))
	return nil
}

// keepReconciled reconciles every reconcileEvery, on the clock, until ctx ends, logging each reconcile that fails.
func (m *mirror) keepReconciled(ctx context.Context) {
	for {
		select {
		case <-ctx.Done():
			return
		case <-m.clock.After(reconcileEvery):
		}
		if err := m.Reconcile(ctx); err != nil && ctx.Err() == nil {
			m.log("a reconcile failed, and runs again in " + reconcileEvery.String() + ": " + err.Error())
		}
	}
}

// Health reports the relay's health: ready while its follower is live, which it is once its first backfill has ended
// and while it follows its relay, and its follower's state.
func (m *mirror) Health(context.Context) (contract.Health, error) {
	state := follow.State(m.state.Load())
	return contract.Health{Ready: state == follow.Live, State: state.String()}, nil
}
