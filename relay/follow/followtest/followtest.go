// Package followtest is test support for the packages that follow a relay: a Source that stands in for a relay, its
// events stored and arriving as the test scripts them. Only tests and other test support import it, which the layout
// tests check.
//
// Its Source keeps the facts of a relay that package follow leans on, as NIP-01 gives them:
//   - a stored read gives the events with created_at from the filter's since to its until, both included, newest
//     first, and of events made in the same second, the lowest ID first;
//   - a limit keeps the newest events;
//   - a live read gives only the events that arrive after it's held, in the order they arrive;
//   - a relay keeps each event once, and of a replaceable or addressable event only the newest version, the lowest
//     ID of those made in the same second; it keeps no ephemeral event, and passes each on to the live reads;
//   - a delete run on the relay's own machine (Remove) is told to no read.
//
// Level: organism.
// Test support.
package followtest

import (
	"cmp"
	"context"
	"iter"
	"slices"
	"sync"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Source is a relay as a test scripts it. It satisfies follow.Source. Several goroutines may use it at once.
type Source struct {
	lock     sync.Mutex
	changed  sync.Cond // broadcast when a live read has given what it held, or closed
	stored   []nostr.Event
	reads    []*liveRead // the live reads open, in the order they were opened
	requests []Request
	fails    []error // the errors the next reads fail with, one each
}

// Request is a read a Source was asked for: its filter, as the reader gave it, and whether it was live.
type Request struct {
	// Filter is the read's filter.
	Filter nostr.Filter
	// Live is whether the read was live.
	Live bool
}

// liveRead is a live read that's open: the events that arrived for it and haven't been given yet.
type liveRead struct {
	filter  nostr.Filter
	pending []nostr.Event
	giving  bool          // whether the read is giving events it took from pending
	dropped error         // the error the read breaks with, once Drop has dropped it
	wake    chan struct{} // holds a signal when pending has grown, or the read was dropped
}

// NewSource makes a source that holds no events.
func NewSource() *Source {
	s := &Source{}
	s.changed.L = &s.lock
	return s
}

// Fail has the next reads fail, one with each error, in order: a read Events is asked for returns the error, as a
// relay that refuses it or can't be reached.
func (s *Source) Fail(errs ...error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.fails = append(s.fails, errs...)
}

// Drop breaks every live read open with err, as a dropped connection does: each gives what it holds, then err.
func (s *Source) Drop(err error) {
	s.lock.Lock()
	defer s.lock.Unlock()
	for _, read := range s.reads {
		read.dropped = err
		signal(read.wake)
	}
}

// Flush waits until every live read open has given what was published for it, its reader has taken the last event
// and the read is waiting for more, or the read has closed. Call it only while each live read is being ranged.
func (s *Source) Flush() {
	s.lock.Lock()
	defer s.lock.Unlock()
	for slices.ContainsFunc(s.reads, func(read *liveRead) bool { return len(read.pending) > 0 || read.giving }) {
		s.changed.Wait()
	}
}

// Store keeps events on the relay as events that arrived before the test began: a stored read gives them, and no
// live read does.
func (s *Source) Store(events ...nostr.Event) {
	s.lock.Lock()
	defer s.lock.Unlock()
	for _, e := range events {
		s.keep(e)
	}
}

// Publish has events arrive at the relay, one after another: it keeps each as Store does, and gives it to each live
// read open whose filter matches it.
func (s *Source) Publish(events ...nostr.Event) {
	s.lock.Lock()
	defer s.lock.Unlock()
	for _, e := range events {
		if s.keep(e) {
			s.give(e)
		}
	}
}

// Remove takes the events of the IDs given off the relay, as a delete run on the relay's own machine does: no read
// gives them again, and no live read is told, as no message carries such a delete. An ID the relay doesn't hold is
// skipped.
func (s *Source) Remove(ids ...string) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.stored = slices.DeleteFunc(s.stored, func(kept nostr.Event) bool { return slices.Contains(ids, kept.ID) })
}

// Duplicate gives events again to each live read open whose filter matches them, without storing them, as a reader
// meets an event twice: from two reads, or from a relay that sends one twice.
func (s *Source) Duplicate(events ...nostr.Event) {
	s.lock.Lock()
	defer s.lock.Unlock()
	for _, e := range events {
		s.give(e)
	}
}

// give gives e to each live read open whose filter matches it.
func (s *Source) give(e nostr.Event) {
	for _, read := range s.reads {
		if read.filter.Matches(e) {
			read.pending = append(read.pending, e)
			signal(read.wake)
		}
	}
}

// keep stores e as a relay does, and reports whether it was new: a relay keeps each event once, keeps no ephemeral
// one, and keeps only the newest version of a replaceable or addressable event, of versions made in the same second
// the lowest ID. A version older than the one it keeps is refused.
func (s *Source) keep(e nostr.Event) bool {
	if slices.ContainsFunc(s.stored, func(kept nostr.Event) bool { return kept.ID == e.ID }) {
		return false
	}
	if e.Kind.Class() == nostr.Ephemeral {
		return true
	}
	if address, has := e.Address(); has {
		index := slices.IndexFunc(s.stored, func(kept nostr.Event) bool {
			keptAddress, _ := kept.Address()
			return keptAddress == address
		})
		if index >= 0 {
			if newestFirst(s.stored[index], e) < 0 {
				return false
			}
			s.stored = slices.Delete(s.stored, index, index+1)
		}
	}
	s.stored = append(s.stored, e)
	return true
}

// Events reads the events f matches, as follow.Source says: a stored read gives those stored, newest first, of one
// second the lowest ID first, as many as f's limit keeps; a live read gives the events published after it opens.
func (s *Source) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	s.lock.Lock()
	defer s.lock.Unlock()
	s.requests = append(s.requests, Request{Filter: copied(f), Live: live})
	if len(s.fails) > 0 {
		err := s.fails[0]
		s.fails = s.fails[1:]
		return nil, err
	}
	if !live {
		return storedRead(s.matching(f)), nil
	}
	read := &liveRead{filter: f, wake: make(chan struct{}, 1)}
	s.reads = append(s.reads, read)
	context.AfterFunc(ctx, func() { s.close(read) })
	return s.liveEvents(ctx, read), nil
}

// Requests gives the reads the source was asked for, in the order they were asked, those that failed too.
func (s *Source) Requests() []Request {
	s.lock.Lock()
	defer s.lock.Unlock()
	return slices.Clone(s.requests)
}

// copied is a copy of f that shares nothing with it, so a reader that changes its filter later changes no request.
func copied(f nostr.Filter) nostr.Filter {
	number := func(n *int64) *int64 {
		if n == nil {
			return nil
		}
		value := *n
		return &value
	}
	f.IDs, f.Authors, f.Kinds = slices.Clone(f.IDs), slices.Clone(f.Authors), slices.Clone(f.Kinds)
	if f.Tags != nil {
		tags := map[string][]string{}
		for name, values := range f.Tags {
			tags[name] = slices.Clone(values)
		}
		f.Tags = tags
	}
	f.Since, f.Until, f.Limit = number(f.Since), number(f.Until), number(f.Limit)
	if f.Search != nil {
		search := *f.Search
		f.Search = &search
	}
	return f
}

// matching gives the stored events f matches, newest first, of one second the lowest ID first, as many as f's limit
// keeps.
func (s *Source) matching(f nostr.Filter) []nostr.Event {
	var found []nostr.Event
	for _, e := range s.stored {
		if f.Matches(e) {
			found = append(found, e)
		}
	}
	slices.SortFunc(found, newestFirst)
	if f.Limit != nil && int64(len(found)) > *f.Limit {
		found = found[:*f.Limit]
	}
	return found
}

// newestFirst orders events newest first, and events made in the same second by their IDs, lowest first.
func newestFirst(a, b nostr.Event) int {
	return cmp.Or(cmp.Compare(b.CreatedAt, a.CreatedAt), cmp.Compare(a.ID, b.ID))
}

// storedRead gives events, then ends.
func storedRead(events []nostr.Event) iter.Seq2[nostr.Event, error] {
	return func(yield func(nostr.Event, error) bool) {
		for _, e := range events {
			if !yield(e, nil) {
				return
			}
		}
	}
}

// liveEvents gives the events that arrive for read until it's dropped or ctx ends, then gives the error.
func (s *Source) liveEvents(ctx context.Context, read *liveRead) iter.Seq2[nostr.Event, error] {
	return func(yield func(nostr.Event, error) bool) {
		defer s.close(read)
		for {
			s.lock.Lock()
			pending, dropped := read.pending, read.dropped
			read.pending, read.giving = nil, len(read.pending) > 0
			s.lock.Unlock()
			for _, e := range pending {
				if !yield(e, nil) {
					return
				}
			}
			s.lock.Lock()
			read.giving = false
			s.changed.Broadcast()
			s.lock.Unlock()
			if dropped != nil {
				yield(nostr.Event{}, dropped)
				return
			}
			select {
			case <-ctx.Done():
				yield(nostr.Event{}, ctx.Err())
				return
			case <-read.wake:
			}
		}
	}
}

// close takes read off the live reads open.
func (s *Source) close(read *liveRead) {
	s.lock.Lock()
	defer s.lock.Unlock()
	s.reads = slices.DeleteFunc(s.reads, func(open *liveRead) bool { return open == read })
	s.changed.Broadcast()
}

// signal leaves a signal on wake, unless one is waiting there already.
func signal(wake chan struct{}) {
	select {
	case wake <- struct{}{}:
	default:
	}
}
