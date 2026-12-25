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
	// PromiseDue is the promise that places the case in the queue, and when it runs out: of the case's promises not
	// yet kept (cases.Case.Unkept), the soonest due, the acknowledgement when both are due at once. It's the zero
	// PromiseDue when none runs: for a case on no clock, or one appealed after its decision kept its resolution.
	cases.PromiseDue
}

// Queue gives the cases q matches that await a decision, those received, acknowledged, held or reviewing, the
// soonest due first by the promise that places each (Queued.PromiseDue); of cases due at one time, the earliest opened
// first, then in the order of their ticket numbers; and after them the cases with no promise running, the earliest
// opened first, then by number. A decided or closed case awaits no decision, so it's never in the queue; nil when no
// case is. The queue holds cases alone: an event held for review is in it only once the module that holds it, such
// as "system:auto-hold", opens a case about it and moves the case to held. So Queue(Query{State: cases.Held}) is the
// queue of held events, Queue(Query{Class: class}) a class's queue, and Queue(Query{Queues: []string{name}}) the queue
// of the staff queue name, each case with the staff queue it's in. It gives every caller what it asks for: which
// staff see which staff queue is for the program that shows them the queue to decide.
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
		queue = append(queue, Queued{CaseFile: file, PromiseDue: soonest(file.Case.Unkept())})
	}
	slices.SortFunc(queue, func(a, b Queued) int {
		return cmp.Or(compareDue(a.Due, b.Due), a.Case.Opened().Compare(b.Case.Opened()),
			cmp.Compare(a.Number.String(), b.Number.String()))
	})
	return queue
}

// soonest is the promise of unkept due first, the earliest in it at a tie; the zero PromiseDue for none.
func soonest(unkept []cases.PromiseDue) cases.PromiseDue {
	if len(unkept) == 0 {
		return cases.PromiseDue{}
	}
	return slices.MinFunc(unkept, func(a, b cases.PromiseDue) int { return a.Due.Compare(b.Due) })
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
