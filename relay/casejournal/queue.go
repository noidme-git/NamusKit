package casejournal

import (
	"cmp"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// Queued is a case in the queue: its file, and the promise that places it.
type Queued struct {
	CaseFile
	// Promise is the promise that places the case in the queue: of the two its clock made, its acknowledgement until
	// it's acknowledged and its resolution until it's decided, the sooner due, the acknowledgement when both are due
	// at once. It's empty when neither runs: for a case on no clock, or one appealed after its decision kept its
	// resolution.
	Promise cases.Promise
	// Due is when Promise runs out; the zero time when none runs.
	Due time.Time
}

// Queue gives the cases q matches that await a decision, those received, acknowledged, held or reviewing, the
// soonest due first by the promise that places each (Queued.Promise); of cases due at one time, the earliest opened
// first, then in the order of their ticket numbers; and after them the cases with no promise running, the earliest
// opened first, then by number. A decided or closed case awaits no decision, so it's never in the queue; nil when no
// case is. A held event is the subject of a held case, so Queue(Query{State: cases.Held}) is the queue of held
// events, and Queue(Query{Class: class}) a class's queue.
//
// The order depends on the cases alone, never on the time or the table: a case keeps the due times it opened with,
// so the queue is the same after the journal is replayed or compacted, on any table.
func (s *Store) Queue(q Query) []Queued {
	s.lock.RLock()
	defer s.lock.RUnlock()
	var queue []Queued
	for _, file := range s.index.matching(q) {
		if state := file.Case.State(); state == cases.Decided || state == cases.Closed {
			continue
		}
		promise, due := running(file.Case)
		queue = append(queue, Queued{CaseFile: file, Promise: promise, Due: due})
	}
	slices.SortFunc(queue, func(a, b Queued) int {
		return cmp.Or(compareDue(a.Due, b.Due), a.Case.Opened().Compare(b.Case.Opened()),
			cmp.Compare(a.Number.String(), b.Number.String()))
	})
	return queue
}

// running is the promise of c's that places it in the queue, and when it runs out: of its acknowledgement, until it
// has been acknowledged, and its resolution, until it has been decided, as package cases keeps them, the sooner due,
// the acknowledgement at a tie; none when neither runs.
func running(c cases.Case) (cases.Promise, time.Time) {
	var promise cases.Promise
	var due time.Time
	for _, p := range []struct {
		promise cases.Promise
		due     time.Time
		keptBy  cases.State
	}{
		{cases.Acknowledgement, c.Due.Acknowledge, cases.Acknowledged},
		{cases.Resolution, c.Due.Resolve, cases.Decided},
	} {
		isKept := slices.ContainsFunc(c.Trail, func(step cases.Step) bool { return step.State == p.keptBy })
		if !p.due.IsZero() && !isKept && (due.IsZero() || p.due.Before(due)) {
			promise, due = p.promise, p.due
		}
	}
	return promise, due
}

// compareDue orders due times the soonest first, and the zero time, no promise, after every other.
func compareDue(a, b time.Time) int {
	switch {
	case a.IsZero() == b.IsZero():
		return a.Compare(b)
	case a.IsZero():
		return 1
	}
	return -1
}
